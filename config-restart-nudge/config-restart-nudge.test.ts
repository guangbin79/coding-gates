// config-restart-nudge.test.ts — 冒烟测试：变更→防抖→恰好一次 prompt→冷却留存→到点自动重投。
// 语义（ocr#1 修复后）：批次留存至实际交付——冷却抑制不清空，到点重投；无会话留存待补排。
// 运行：bun config-restart-nudge/config-restart-nudge.test.ts（自建临时 watch 目录，不触真实配置）
import { mkdirSync, mkdtempSync, rmSync, statSync, writeFileSync, utimesSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { setTimeout as sleep } from "node:timers/promises";
import assert from "node:assert";

const dir = mkdtempSync(join(tmpdir(), "restart-nudge-test-"));
mkdirSync(join(dir, "state"), { recursive: true });
mkdirSync(join(dir, "plugins"));
process.env.XDG_STATE_HOME = join(dir, "state"); // 状态隔离：不污染真实 ~/.local/state（R2-A-F4）
process.env.RESTART_NUDGE_WATCH_DIR = dir;
process.env.RESTART_NUDGE_DEBOUNCE_S = "0";
process.env.RESTART_NUDGE_COOLDOWN_S = "3";
process.env.RESTART_NUDGE_DEBUG = "1";

const prompts = [];
let pushEvent = () => {};
const { default: plugin } = await import("./config-restart-nudge.ts");

const cleanup = plugin.setup({
  session: {
    // parentID: null → 顶层会话，prompt 应直达
    get: async () => ({ parentID: null }),
    prompt: async (p) => {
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

// 会话注册：模拟一次完成事件 → lastSid 就位
pushEvent({ type: "session.execution.succeeded", data: { sessionID: "ses_test" } });
await sleep(100);

// ① 配置根直写 opencode.json → 防抖后恰好 1 次 prompt，文本含命令与文件名
writeFileSync(join(dir, "opencode.json"), "{}");
await sleep(1500);
assert.strictEqual(prompts.length, 1, `expected 1 prompt, got ${prompts.length}`);
assert.match(prompts[0].text, /opencode service restart/);
assert.match(prompts[0].text, /opencode\.json/);
assert.strictEqual(prompts[0].sessionID, "ses_test");

// ② 冷却窗内（3s）第二次变更 → 被抑制且留存（不清批次）
writeFileSync(join(dir, "package.json"), "{}");
await sleep(600);
assert.strictEqual(prompts.length, 1, "cooldown window must suppress second prompt");

// ③ 冷却到点自动重投留存批次（package.json），随后 service.json 进新冷却→到点再交付
await sleep(2600); // t≈4.8s：重投已发生（≈3.1s），service.json 将在 ≈6.1s 交付
writeFileSync(join(dir, "service.json"), "{}");
await sleep(2400);
assert.strictEqual(prompts.length, 3, `expected retained+refired delivery (3), got ${prompts.length}`);
assert.match(prompts[1].text, /package\.json/, "retained batch must deliver on cooldown expiry");
assert.match(prompts[2].text, /service\.json/, "service.json must deliver after its cooldown");

// ④ 非监视面（如无关文件）→ 不触发
writeFileSync(join(dir, "unrelated.txt"), "x");
await sleep(800);
assert.strictEqual(prompts.length, 3, "unrelated file must not nudge");

// ⑤ 指纹去重（有判别力版）：③ 的冷却窗（至 ≈9.1s）已过，此处唯一可能拦截面＝指纹——
// 还原 mtime（秒粒度指纹可复现）重放同一变更 → 已播指纹必须跳过。剥除指纹逻辑此断言必红（R2-A-F1/F2 修复）。
await sleep(2600); // t≈9.6s，跨过冷却
const cj = join(dir, "opencode.json");
const st0 = statSync(cj);
writeFileSync(cj, "{}"); // 内容重写触发 watch 事件
utimesSync(cj, st0.atime, st0.mtime); // 还原 mtime → 与 ① 同一秒粒度指纹
await sleep(800);
assert.strictEqual(prompts.length, 3, "same fingerprint (file set + mtime second) must not re-nudge");

// ⑥ 真新变更（mtime 进入新秒 → 新指纹）→ 去重不误伤，照常播
writeFileSync(cj, "{\n}"); // 新 mtime → 新指纹
await sleep(800);
assert.strictEqual(prompts.length, 4, `expected new-fingerprint delivery, got ${prompts.length}`);
assert.match(prompts[3].text, /opencode\.json/);

try {
  cleanup?.();
} catch {
  /* noop */
}
rmSync(dir, { recursive: true, force: true });
console.log("config-restart-nudge smoke: PASS");
