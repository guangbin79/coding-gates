#!/usr/bin/env bash
# agents-md-guard-selftest.sh — agents-md-guard lint 闸自检（模式照抄 settle-auto-selftest.sh）
# 断言：①插件可加载（bun import，default export id 正确）
#      ②行为：AGENTS.md 编辑后 lint 桩 rc=1 → nudge（含修复要点/豁免开关）；
#        rc=0 → 不 nudge；60s 冷却内不重复
#      ③触发面：非 AGENTS basename 不调 lint；AGENTS.global.md 同样触发
#      ④kill switch：AGENTS_MD_GUARD_OFF=1 → 零 hook
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLUGIN="$ROOT/agents-md-guard/agents-md-guard.ts"
command -v bun >/dev/null 2>&1 || {
    echo "agents-md-guard-selftest: bun unavailable, abort"; exit 127
}
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/agents-md-guard-selftest.XXXXXX")"
trap 'rm -rf "$SCRATCH"' EXIT
PASS=0
FAIL=0
ok() {
    PASS=$((PASS + 1))
    echo "ok: $1"
}
bad() {
    FAIL=$((FAIL + 1))
    echo "FAIL: $1"
}

# lint 桩：文件含 GOOD 过闸，否则 rc=1 带 fixed 输出；留调用计数
cat >"$SCRATCH/stub-lint" <<EOF
#!/usr/bin/env bash
echo "invoked" >> "$SCRATCH/stub-count"
if grep -q GOOD -- "\$1"; then exit 0; fi
echo "bullet too long: line 3" >&2
exit 1
EOF
chmod +x "$SCRATCH/stub-lint"

export AGENTS_MD_LINT_CMD="$SCRATCH/stub-lint"

mkdir -p "$SCRATCH/GOOD" "$SCRATCH/BAD" "$SCRATCH/docs"
echo GOOD >"$SCRATCH/GOOD/AGENTS.md"
echo BAD >"$SCRATCH/BAD/AGENTS.md"
echo BAD >"$SCRATCH/BAD/AGENTS.global.md"
echo note >"$SCRATCH/docs/notes.md"

cat >"$SCRATCH/behavior.ts" <<EOF
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
const poll = async (f: () => boolean, ms = 2000) => {
  const end = Date.now() + ms;
  while (Date.now() < end) { if (f()) return true; await sleep(20); }
  return f();
};
const prompts: string[] = [];
const SID = "ses_lint";
const ctx: any = {
  tool: { hook: (ev: string, f: any) => { if (ev === "execute.after") (ctx as any).after = f; } },
  session: { prompt: async ({ text }: any) => { prompts.push(text); } },
};
const m = await import("$PLUGIN");
m.default.setup(ctx);
const call = (p: string, tool = "edit") => ctx.after({ tool, sessionID: SID, input: { filePath: p } });

// ② rc=0 → 不 nudge
call("$SCRATCH/GOOD/AGENTS.md");
await sleep(300);
if (prompts.length !== 0) { console.error("nudged on lint PASS"); process.exit(2); }
// ② rc=1 → nudge（含要点与豁免开关）
call("$SCRATCH/BAD/AGENTS.md");
if (!(await poll(() => prompts.length === 1))) { console.error("no nudge on lint FAIL"); process.exit(3); }
if (!prompts[0].includes("agents-md-guard") || !prompts[0].includes("rc=1") || !prompts[0].includes("AGENTS_MD_GUARD_OFF")) {
  console.error("nudge missing key guidance: " + prompts[0]); process.exit(4);
}
// ③ 冷却：同会话立即再失败不重复 nudge（lint 桩照常跑）
call("$SCRATCH/BAD/AGENTS.md");
await sleep(300);
if (prompts.length !== 1) { console.error("nudge ignored cooldown"); process.exit(5); }
// ③ 非 AGENTS basename 不触发 lint
call("$SCRATCH/docs/notes.md");
await sleep(300);
// ③ AGENTS.global.md 同样进 lint 面（冷却内不 nudge）
call("$SCRATCH/BAD/AGENTS.global.md");
await sleep(300);
if (prompts.length !== 1) { console.error("global variant nudge broke cooldown"); process.exit(6); }
const cnt = Number((await import("node:fs")).readFileSync("$SCRATCH/stub-count", "utf-8").trim().split("\n").length);
// GOOD(1) + BAD(2) + global(1) = 4；docs/notes.md 不应触发
if (cnt !== 4) { console.error("lint stub invoked " + cnt + " times, expect 4"); process.exit(7); }
console.log("behavior-ok");
EOF
if out="$(bun run "$SCRATCH/behavior.ts" 2>&1)"; then
    ok "lint rc1 nudge/rc0 放行/冷却/触发面（basename + global 变体）"
else
    bad "行为断言失败: $out"
fi

cat >"$SCRATCH/off.ts" <<EOF
process.env.AGENTS_MD_GUARD_OFF = "1";
const ctx: any = { tool: { hook: () => { console.error("hook registered under AGENTS_MD_GUARD_OFF=1"); process.exit(1); } } };
const m = await import("$PLUGIN");
m.default.setup(ctx);
console.log("off-ok");
EOF
if bun run "$SCRATCH/off.ts" >/dev/null 2>&1; then ok "kill switch AGENTS_MD_GUARD_OFF=1 → 零 hook"; else bad "kill switch 失效"; fi

echo "----------------------------------------"
echo "pass=$PASS fail=$FAIL"
[ "$FAIL" -eq 0 ]
