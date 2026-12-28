#!/usr/bin/env bash
# silicon-guard-selftest.sh — silicon-guard 记忆 CLI 危险面闸自检（模式照抄 git-guard-selftest.sh）
# 断言：①插件可加载（bun import，default export id 正确）
#      ②时段闸：maintain --apply 于非 02 时 BLOCK（含全路径/链式形态），02 时放行
#      ③旧口拦截：memory supersede|promote BLOCK，正确的一级 promote/retire 与
#        memory capture 不误伤
#      ④kill switch：SILICON_GUARD_OFF=1 → 零 hook
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLUGIN="$ROOT/silicon-guard/silicon-guard.ts"
command -v bun >/dev/null 2>&1 || {
    echo "silicon-guard-selftest: bun unavailable, abort"; exit 127
}
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/silicon-guard-selftest.XXXXXX")"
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

export SILICON_GUARD_TEST_HOUR=15 # 非 02 时：闸应拦

cat >"$SCRATCH/behavior.ts" <<EOF
let cb: any = null;
const ctx: any = {
  tool: { hook: (ev: string, f: any) => { if (ev === "execute.before") cb = f; } },
  // v2 风格事件循环桩：立即结束，cleanup() 保证进程净退出
  event: { subscribe: async function* () { return; } },
};
const m = await import("$PLUGIN");
const cleanup = m.default.setup(ctx);
const call = (c: string, tool = "bash") => cb({ tool, sessionID: "ses_selftest", input: { command: c } });
const blocked = [
  "silicon-memory maintain --apply",
  "silicon-memory maintain --apply --json",
  "/home/guangbin/.local/bin/silicon-memory maintain --apply",
  "echo hi && silicon-memory maintain --apply",   // 链式第二段命中
  "semantic-memory maintain --apply",              // 旧名二进制同样覆盖
  "silicon-memory memory supersede x --by y",      // 旧口直调
  "semantic-memory memory promote x --to p",
];
for (const c of blocked) {
  try { await call(c); console.error("NOT gated: " + c); process.exit(2); }
  catch (e: any) {
    if (!String(e?.message).includes("[silicon-guard]")) { console.error("wrong error for " + c + ": " + e?.message); process.exit(3); }
  }
}
const allowed = [
  "silicon-memory load --project x --session s --json",
  "silicon-memory settle --project x --session s --json",
  "silicon-memory query 测试",
  "silicon-memory retire x --by y",                // 公开面放行
  "silicon-memory promote x --to p",               // 一级 promote 不误伤
  "silicon-memory memory capture experience --from d.md",
  "silicon-memory maintain",                       // 无 --apply（预览形态）不拦
  "git status",
];
for (const c of allowed) {
  try { await call(c); } catch (e: any) { console.error("false positive: " + c + " → " + e?.message); process.exit(4); }
}
console.log("behavior-ok");
EOF
if out="$(bun run "$SCRATCH/behavior.ts" 2>&1)"; then
    ok "时段闸（15 时拦 maintain --apply）＋旧口拦截＋公开面/预览形态放行"
else
    bad "行为断言失败: $out"
fi

# ② 02 时放行：唯一调度窗内不拦
export SILICON_GUARD_TEST_HOUR=2
cat >"$SCRATCH/hour2.ts" <<EOF
const ctx: any = {
  tool: { hook: (ev: string, f: any) => { if (ev === "execute.before") (ctx as any).before = f; } },
  event: { subscribe: async function* () { return; } },
};
const m = await import("$PLUGIN");
m.default.setup(ctx);
try { await ctx.before({ tool: "bash", sessionID: "s", input: { command: "silicon-memory maintain --apply" } }); }
catch (e: any) { console.error("02 时仍拦: " + e?.message); process.exit(2); }
console.log("hour2-ok");
EOF
if bun run "$SCRATCH/hour2.ts" >/dev/null 2>&1; then ok "02 时调度窗内 maintain --apply 放行"; else bad "02 时误拦"; fi

unset SILICON_GUARD_TEST_HOUR
cat >"$SCRATCH/off.ts" <<EOF
process.env.SILICON_GUARD_OFF = "1";
const ctx: any = { tool: { hook: () => { console.error("hook registered under SILICON_GUARD_OFF=1"); process.exit(1); } } };
const m = await import("$PLUGIN");
m.default.setup(ctx);
console.log("off-ok");
EOF
if bun run "$SCRATCH/off.ts" >/dev/null 2>&1; then ok "kill switch SILICON_GUARD_OFF=1 → 零 hook"; else bad "kill switch 失效"; fi

echo "----------------------------------------"
echo "pass=$PASS fail=$FAIL"
[ "$FAIL" -eq 0 ]
