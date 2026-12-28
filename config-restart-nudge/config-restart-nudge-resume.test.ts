// config-restart-nudge-resume.test.ts — 冒烟测试：重启恢复能力（TDD 先红后绿，2026-11-11）。
// 覆盖七场景：① boot 认领恢复（busy+resume 各一条、ts 升序、文案、名册 rename 消失）
// ② 认领唯一性（第二实例零注入）③ 事件记账语义（started→busy / interrupted(shutdown)→resume /
// interrupted(user)→gone / succeeded→gone）④ 注入失败重试后成功 ⑤ RESTART_RESUME_OFF kill switch
// ⑥ pid 存活守卫（写入进程仍活→跳过注入；死 pid→照常恢复，2026-11-12 热重载误报事故）
// ⑦ 记账带 pid（started 记账的名册条目携带写入进程 pid）。
// 运行：bun config-restart-nudge/config-restart-nudge-resume.test.ts（自建临时目录，不触真实配置）
import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { setTimeout as sleep } from "node:timers/promises";
import assert from "node:assert";

const dir = mkdtempSync(join(tmpdir(), "restart-resume-test-"));
mkdirSync(join(dir, "state"), { recursive: true });
mkdirSync(join(dir, "plugins"));
process.env.XDG_STATE_HOME = join(dir, "state"); // 状态隔离：不污染真实 ~/.local/state
process.env.RESTART_NUDGE_WATCH_DIR = dir;
process.env.RESTART_NUDGE_DEBOUNCE_S = "0";
process.env.RESTART_RESUME_RETRY_MS = "50"; // ④ 场景重试间隔调小

type PromptMsg = { sessionID: string; text: string };
type FakeCtx = {
  session: {
    get: () => Promise<{ parentID: string | null }>;
    prompt: (p: PromptMsg) => Promise<unknown>;
  };
  event: { subscribe: () => AsyncGenerator<unknown> };
};

const rosterPath = join(dir, "state", "opencode-restart-resume.json");
const prompts: PromptMsg[] = [];
let pushEvent = () => {};
const cleanups: unknown[] = [];
const { default: plugin } = await import("./config-restart-nudge.ts");

// fake ctx：prompt 可控首 N 次抛错（④）；event 流经 pushEvent 注入
const mkCtx = (failFirst = 0) => ({
  session: {
    get: async () => ({ parentID: null }),
    prompt: async (p: PromptMsg) => {
      if (failFirst > 0) {
        failFirst--;
        throw new Error("SessionBusyError(fake)");
      }
      prompts.push(p);
      return {};
    },
  },
  event: {
    subscribe: async function* () {
      while (true) yield await new Promise((r) => (pushEvent = r));
    },
  },
});
const setupNew = (ctx: FakeCtx) => cleanups.push(plugin.setup(ctx));
const readRoster = () => JSON.parse(readFileSync(rosterPath, "utf8"));

// ① boot 恢复：预置名册（busy+resume+gone）→ 认领消费 → ts 升序注入、文案含关键词、名册 rename 消失
writeFileSync(
  rosterPath,
  JSON.stringify({
    ses_busy: { ts: 2000, state: "busy" },
    ses_a: { ts: 1000, state: "resume" },
    ses_gone: { ts: 1500, state: "gone" },
  }),
);
setupNew(mkCtx());
await sleep(300);
assert.strictEqual(prompts.length, 2, `boot resume must inject busy+resume only, got ${prompts.length}`);
assert.strictEqual(prompts[0].sessionID, "ses_a", "inject in ts ascending order");
assert.strictEqual(prompts[1].sessionID, "ses_busy");
for (const p of prompts) {
  assert.match(p.text, /服务已重启/);
  assert.match(p.text, /核对现场/);
}
assert.ok(!existsSync(rosterPath), "roster must be renamed away on claim");

// ② 认领唯一性：紧接着第二实例 setup → 名册已被认领（ENOENT）→ 零注入
const before2 = prompts.length;
setupNew(mkCtx());
await sleep(300);
assert.strictEqual(prompts.length, before2, "second boot must not inject (claim uniqueness)");

// ③ 记账语义：逐步断言名册文件内容（事件由最新实例的循环消费）
pushEvent({ type: "session.execution.started", data: { sessionID: "ses_w" } });
await sleep(150);
assert.strictEqual(readRoster().ses_w.state, "busy", "started → busy");
pushEvent({ type: "session.execution.interrupted", data: { sessionID: "ses_w", reason: "shutdown" } });
await sleep(150);
assert.strictEqual(readRoster().ses_w.state, "resume", "interrupted(shutdown) → resume");
pushEvent({ type: "session.execution.interrupted", data: { sessionID: "ses_w", reason: "user" } });
await sleep(150);
assert.strictEqual(readRoster().ses_w.state, "gone", "interrupted(user) → gone");
pushEvent({ type: "session.execution.succeeded", data: { sessionID: "ses_w" } });
await sleep(150);
assert.strictEqual(readRoster().ses_w.state, "gone", "succeeded → gone");
pushEvent({ type: "session.execution.failed", data: { sessionID: "ses_w" } });
await sleep(150);
assert.strictEqual(readRoster().ses_w.state, "gone", "failed → gone");
pushEvent({ type: "session.idle", data: { sessionID: "ses_w" } });
await sleep(150);
assert.strictEqual(readRoster().ses_w.state, "gone", "idle → gone");

// ④ 注入失败限次重试成功：prompt 首次抛错 → 50ms 间隔重试 → 成功注入
writeFileSync(rosterPath, JSON.stringify({ ses_retry: { ts: 3000, state: "resume" } }));
const before4 = prompts.length;
setupNew(mkCtx(1));
await sleep(600);
assert.strictEqual(prompts.length, before4 + 1, "failed injection must retry and succeed");
assert.strictEqual(prompts.at(-1).sessionID, "ses_retry");

// ⑥ pid 存活守卫：写入进程仍活（本测试进程）→ 跳过恢复注入；死 pid → 照常注入
// （2026-11-12 事故：配置保存/新项目发现会热重载插件，setup 被当重启向仍存活的 busy 会话群发误报）
const deadPid = spawnSync("true").pid; // spawnSync 同步回收，保证该 pid 已退出
writeFileSync(
  rosterPath,
  JSON.stringify({
    ses_live: { ts: 5000, state: "busy", pid: process.pid },
    ses_dead: { ts: 5100, state: "resume", pid: deadPid },
  }),
);
const before6 = prompts.length;
setupNew(mkCtx());
await sleep(300);
assert.strictEqual(prompts.length, before6 + 1, "live writer must be skipped, only dead writer injected");
assert.strictEqual(prompts.at(-1).sessionID, "ses_dead");

// ⑦ 记账带 pid：started 记账的名册条目携带写入进程 pid
pushEvent({ type: "session.execution.started", data: { sessionID: "ses_pid" } });
await sleep(150);
assert.strictEqual(readRoster().ses_pid.pid, process.pid, "roster entry must carry writer pid");

// ⑤ RESTART_RESUME_OFF=1：零注入、名册原样留存（不认领）、不记账
process.env.RESTART_RESUME_OFF = "1";
const preset = { ses_off: { ts: 4000, state: "resume" } };
writeFileSync(rosterPath, JSON.stringify(preset));
const before5 = prompts.length;
setupNew(mkCtx());
await sleep(300);
assert.strictEqual(prompts.length, before5, "kill switch: no injection");
assert.ok(existsSync(rosterPath), "kill switch: roster must stay untouched");
pushEvent({ type: "session.execution.started", data: { sessionID: "ses_off_x" } });
await sleep(200);
assert.deepStrictEqual(JSON.parse(readFileSync(rosterPath, "utf8")), preset, "kill switch: no accounting");

for (const c of cleanups) {
  try {
    c?.();
  } catch {
    /* noop */
  }
}
rmSync(dir, { recursive: true, force: true });
console.log("config-restart-nudge-resume smoke: PASS");
