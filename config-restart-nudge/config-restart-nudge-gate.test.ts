// config-restart-nudge-gate.test.ts — 冒烟测试：重启拦截闸（TDD，2026-01-02）。
// 覆盖：无 busy 放行 / busy 阻拦列明细（best-effort＋session.get 失败兜底）/ gone·死 pid 不误拦 /
// 同意放行口（=1 含 export 形放行，=0/=false 拦截）/ 多形态命令命中与不误拦 / 名册损坏 fail-open＋日志 /
// 旧 mock ctx 不注册 / RESTART_GATE_OFF=1 kill switch。运行：bun config-restart-nudge/config-restart-nudge-gate.test.ts
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import assert from "node:assert";

const dir = mkdtempSync(join(tmpdir(), "restart-gate-test-"));
mkdirSync(join(dir, "state"), { recursive: true });
process.env.XDG_STATE_HOME = join(dir, "state"); // 状态隔离：不污染真实 ~/.local/state
process.env.RESTART_NUDGE_WATCH_DIR = dir; // 闸不依赖 watcher：空目录即可建 watch
process.env.RESTART_RESUME_OFF = "1"; // 名册留盘，不被 boot 认领吃掉
process.env.RESTART_NUDGE_DEBUG = "1";

type GateEvent = { tool?: string; input?: { command?: string }; sessionID?: string };
let gate: ((e: GateEvent) => Promise<void>) | null = null;
const mkCtx = (get?: () => Promise<unknown>) => ({
  session: {
    get: get ?? (async () => ({ parentID: null, title: "主任务", directory: "/w/demo" })),
    prompt: async () => ({}),
  },
  event: {
    subscribe: async function* () {
      await new Promise(() => {});
    },
  },
  tool: {
    hook: (kind: string, fn: (e: GateEvent) => Promise<void>) => {
      if (kind === "execute.before") gate = fn;
    },
  },
});

const { default: plugin } = await import("./config-restart-nudge.ts");
const rosterPath = join(dir, "state", "opencode-restart-resume.json");
const logPath = join(dir, "state", "opencode-restart-nudge.log");
const deadPid = spawnSync("true").pid; // spawnSync 同步回收，保证该 pid 已退出
const setRoster = (v: unknown) => writeFileSync(rosterPath, JSON.stringify(v));
const call = (command: string, tool = "bash") => {
  if (!gate) throw new Error("gate hook not registered");
  return gate({ tool, input: { command }, sessionID: "ses_self" });
};
const allowed = async (command: string, tool?: string) => call(command, tool); // 不抛即放行
const blocked = (command: string) => assert.rejects(call(command), /正在执行|OPENCODE_RESTART_CONSENT=1/);

const cleanups: unknown[] = [];
cleanups.push(plugin.setup(mkCtx()));
assert.ok(gate, "ctx.tool.hook 在场必须注册拦截闸");

// ① 无名册/无 busy：放行＋debug 日志
await allowed("opencode service restart");
assert.match(readFileSync(logPath, "utf8"), /restart allowed, no busy sessions/);

// ② busy＋活 pid：拦，明细含 sessionID/标题/目录/时长/同意放行口
setRoster({ ses_task: { ts: Date.now() - 5 * 60000, state: "busy", pid: process.pid } });
await assert.rejects(call("opencode service restart"), (e: Error) => {
  assert.match(e.message, /正在执行/);
  assert.match(e.message, /ses_task.*主任务.*目录 \/w\/demo.*已运行约 5 分钟/);
  assert.match(e.message, /OPENCODE_RESTART_CONSENT=1 opencode service restart/);
  assert.match(e.message, /未经用户明确同意/);
  return true;
});

// ③ ctx.session.get 失败：兜底仍拦，sessionID 在案
gate = null;
cleanups.push(plugin.setup(mkCtx(() => Promise.reject(new Error("session db gone")))));
assert.ok(gate, "second instance must register gate");
await assert.rejects(call("opencode service restart"), /ses_task/);

// ④ gone 会话与死 pid 陈旧条目不误拦
setRoster({
  ses_gone: { ts: Date.now(), state: "gone", pid: process.pid },
  ses_stale: { ts: Date.now(), state: "busy", pid: deadPid },
});
await allowed("opencode service restart");

// ⑤ 用户同意面：=1（前置/export 形/bash -c 内嵌）放行；=0/=false/=true 仍拦；跨段/参数位/后段 export 不算同意
setRoster({ ses_task: { ts: Date.now(), state: "busy", pid: process.pid } });
await allowed("OPENCODE_RESTART_CONSENT=1 opencode service restart");
await allowed("export OPENCODE_RESTART_CONSENT=1 && opencode service restart");
await allowed('bash -c "OPENCODE_RESTART_CONSENT=1 opencode service restart"');
await allowed("OPENCODE_RESTART_CONSENT=1 bash -c 'opencode service restart'");
await blocked("OPENCODE_RESTART_CONSENT=0 opencode service restart");
await blocked("OPENCODE_RESTART_CONSENT=false opencode service restart");
await blocked("OPENCODE_RESTART_CONSENT=true opencode service restart");
await blocked("echo OPENCODE_RESTART_CONSENT=1 && opencode service restart"); // 参数位≠赋值位，不算同意
await blocked("opencode service restart; export OPENCODE_RESTART_CONSENT=1"); // 后段 export 不前向生效
await blocked("OPENCODE_RESTART_CONSENT=1; opencode service restart"); // 裸赋值非 export 不跨段
await blocked("OPENCODE_RESTART_CONSENT=1 echo ok && opencode service restart"); // 赋值仅作用 echo

// ⑥ 多形态命中：stop/绝对/相对路径/env 前缀/多段（&&/;/||/|）/bash -c/sh -c
for (const c of [
  "opencode service stop",
  "/usr/local/bin/opencode service restart",
  "./opencode service restart",
  "FOO=1 opencode service restart",
  "cd /tmp && opencode service restart",
  "echo done; opencode service restart",
  "true || opencode service restart",
  "cat x | grep y; opencode service stop",
  'bash -c "opencode service restart"',
  "sh -c 'opencode service stop'",
  "echo hi\nopencode service restart", // 换行是命令分隔符
  "echo $(opencode service restart)", // 命令替换会执行
  "echo `opencode service restart`", // 反引号替换会执行
  "(opencode service restart)", // 子壳会执行
  "eval 'opencode service restart'",
  "exec opencode service restart",
  "command opencode service restart",
  "sudo -u root opencode service restart",
  "env -i opencode service restart",
  "nice -n 5 opencode service restart",
  "sudo -n opencode service restart", // 无值旗标不连跳
  "sudo -n -u root opencode service restart", // 旗标串不早停
  "sudo -u root -E opencode service restart",
  "setsid opencode service restart", // 仓内后台家规习语
  "timeout 30 opencode service restart", // 首个位置参数＝时长
  "stdbuf -oL opencode service restart",
  "stdbuf -o L opencode service restart", // 分离值旗标
  "doas opencode service restart",
  "opencode \\\n  service restart", // bash 续行符：两行拼一条命令
  "echo $(echo $(opencode service restart))", // 嵌套替换最内层会执行
  "bash -c 'export OPENCODE_RESTART_CONSENT=1'; opencode service restart", // 子壳 export 不传播父壳
  "echo $(export OPENCODE_RESTART_CONSENT=1); opencode service restart",
  "OPENCODE_RESTART_CONSENT=[1] opencode service restart", // 值非字面 1 非同意
]) {
  await blocked(c);
}

// ⑦ 不误拦：status/--help/echo/grep 文本输出、非 shell 工具面
for (const c of [
  "opencode service status",
  "opencode service --help",
  "echo 'opencode service restart'",
  'echo "opencode service restart"',
  "grep 'opencode service restart' notes.txt",
  "echo hello && grep opencode service restart x.txt",
  "echo a\\; opencode service restart", // \; 是转义字符非分隔符，不拆段
  "echo '$(opencode service restart)'", // 单引号字面量不执行
  "command -v opencode service restart", // command -v 只打印路径
]) {
  await allowed(c);
}
await allowed("opencode service restart", "edit");

// ⑧ 名册损坏：fail-open 放行＋无条件日志（非 debug 面）
writeFileSync(rosterPath, "{broken json");
await allowed("opencode service restart");
assert.match(readFileSync(logPath, "utf8"), /restart-gate evaluation failed, fail-open/);

// ⑨ 旧 mock ctx（无 tool 面）：setup 不炸、不注册
gate = null;
const bare = mkCtx();
cleanups.push(plugin.setup({ session: bare.session, event: bare.event }));
assert.strictEqual(gate, null, "无 tool 面（旧 mock ctx）不得注册");

// ⑩ RESTART_GATE_OFF=1 kill switch：不注册
gate = null;
process.env.RESTART_GATE_OFF = "1";
cleanups.push(plugin.setup(mkCtx()));
assert.strictEqual(gate, null, "kill switch 不得注册");

for (const c of cleanups) {
  try {
    c?.();
  } catch {
    /* noop */
  }
}
rmSync(dir, { recursive: true, force: true });
console.log("config-restart-nudge-gate smoke: PASS");
