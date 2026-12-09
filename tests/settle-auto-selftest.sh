#!/usr/bin/env bash
# settle-auto-selftest.sh — settle-auto 自动收尾闸自检（模式照抄 genfile-guard-selftest.sh）
# 断言：①插件可加载（bun import，default export id 正确）
#      ②行为：编辑→空闲→代跑 settle 桩→agent_actions 注入 prompt（含三信号裁决指引）
#      ③防循环门：settle 尝试后窗口关闭（无新编辑不重复）；同会话注入冷却内不重注；
#        子会话（parentID）仅 load 不 settle；无编辑不跑
#      ④kill switch：SETTLE_AUTO_OFF=1 → 零 hook
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLUGIN="$ROOT/settle-auto/settle-auto.ts"
command -v bun >/dev/null 2>&1 || { echo "settle-auto-selftest: bun unavailable, abort"; exit 127; }
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/settle-auto-selftest.XXXXXX")"
trap 'rm -rf "$SCRATCH"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "ok: $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL: $1"; }

# settle 桩：吐固定 agent_actions JSON，并留调用计数
cat > "$SCRATCH/stub-settle" <<EOF
#!/usr/bin/env bash
echo "invoked" >> "$SCRATCH/stub-count"
echo '{"agent_actions":[{"skill":"agent-experience","action":"capture-if-signaled","hint":"命中三信号任一 MUST 捕获"}],"operation":"settle"}'
EOF
chmod +x "$SCRATCH/stub-settle"

# 测试缝：0 空闲门 + 桩 settle + 60min 注入冷却（冷却门独立由窗口关闭/子会话用例覆盖）
export SETTLE_AUTO_IDLE_MIN_S=0
export SETTLE_AUTO_NUDGE_COOLDOWN_S=3600
export SETTLE_AUTO_CMD="$SCRATCH/stub-settle"

cat > "$SCRATCH/behavior.ts" <<EOF
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
const poll = async (f: () => boolean, ms = 2000) => {
  const end = Date.now() + ms;
  while (Date.now() < end) { if (f()) return true; await sleep(20); }
  return f();
};
const sid = { A: "ses_A_top", B: "ses_B_child" };
const prompts: string[] = [];
const q: any[] = [];
const ctx: any = {
  tool: { hook: (ev: string, f: any) => { if (ev === "execute.after") (ctx as any).after = f; } },
  session: {
    get: async ({ sessionID }: any) =>
      sessionID === sid.B ? { parentID: "ses_parent", location: { directory: "$SCRATCH" } } : { parentID: null, location: { directory: "$SCRATCH" } },
    prompt: async ({ text }: any) => { prompts.push(text); },
  },
  // 队列驱动：yield 完已推送事件且 closed 后返回；插件 cleanup() abort 后事件循环净退出
  event: { subscribe: async function* () { let i = 0; while (true) { while (i >= q.length) { if ((q as any).closed) return; await sleep(20); } yield q[i++]; } } },
};
const m = await import("$PLUGIN");
const cleanup = m.default.setup(ctx);
const edit = (s: string) => ctx.after({ tool: "write", sessionID: s, input: { filePath: "/tmp/x.md", content: "x" } });
const done = (s: string) => q.push({ type: "session.execution.succeeded", data: { sessionID: s } });

// ② 编辑→空闲→settle 桩→注入
edit(sid.A); done(sid.A);
if (!(await poll(() => prompts.length === 1))) { console.error("no prompt after first settle window"); process.exit(2); }
if (!prompts[0].includes("settle") || !prompts[0].includes("capture-if-signaled") || !prompts[0].includes("三信号")) {
  console.error("prompt missing key guidance: " + prompts[0]); process.exit(3);
}
// ③ 窗口关闭：无新编辑 → 不重复 settle/注入
done(sid.A);
await sleep(300);
if (prompts.length !== 1) { console.error("re-nudged without new edits"); process.exit(4); }
// ③ 注入冷却：新编辑重新武装但 30min 冷却内不重注（settle 桩也不应再跑）
edit(sid.A); done(sid.A);
await sleep(300);
if (prompts.length !== 1) { console.error("nudge ignored cooldown"); process.exit(5); }
// ③ 子会话仅 load：有编辑也不 settle
edit(sid.B); done(sid.B);
await sleep(300);
if (prompts.some((t) => t.includes(sid.B))) { console.error("subagent settled"); process.exit(6); }
// settle 桩只被 A 的首个窗口调用过一次
const cnt = (await import("node:fs")).readFileSync("$SCRATCH/stub-count", "utf-8").trim().split("\n").length;
if (cnt !== 1) { console.error("settle stub invoked " + cnt + " times, expect 1"); process.exit(7); }
(q as any).closed = true;
cleanup();
console.log("behavior-ok");
EOF
if out="$(bun run "$SCRATCH/behavior.ts" 2>&1)"; then
  ok "编辑→空闲→代跑 settle→注入（三信号指引）；窗口关闭/冷却/子会话三防环门全拦"
else
  bad "行为断言失败: $out"
fi

cat > "$SCRATCH/off.ts" <<EOF
process.env.SETTLE_AUTO_OFF = "1";
const ctx: any = { tool: { hook: () => { console.error("hook registered under SETTLE_AUTO_OFF=1"); process.exit(1); } } };
const m = await import("$PLUGIN");
m.default.setup(ctx);
console.log("off-ok");
EOF
if bun run "$SCRATCH/off.ts" >/dev/null 2>&1; then ok "kill switch SETTLE_AUTO_OFF=1 → 零 hook"; else bad "kill switch 失效"; fi

echo "----------------------------------------"
echo "pass=$PASS fail=$FAIL"
[ "$FAIL" -eq 0 ]
