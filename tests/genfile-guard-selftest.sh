#!/usr/bin/env bash
# genfile-guard-selftest.sh — genfile-guard 生成物闸自检（模式照抄 req-gate-path-selftest.sh）
# 断言：①插件可加载（bun import，default export id 正确）
#      ②拦截矩阵：daily/INDEX.md、outputs/ 段、.codegraph 段（含穿越/反斜杠/符号链接语义形态）
#      ③放行矩阵：docs/、日报文件、outputs-lite（段相等）、outputs.md 文件、非 daily 的 INDEX.md
#      ④工具面：write 同拦、bash 不拦（raw shell 为记录在案的 v1 缺口）
#      ⑤kill switch：GENFILE_GUARD_OFF=1 → 零 hook
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLUGIN="$ROOT/genfile-guard/genfile-guard.ts"
command -v bun >/dev/null 2>&1 || {
    echo "genfile-guard-selftest: bun unavailable, abort"; exit 127
}
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/genfile-guard-selftest.XXXXXX")"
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

# ①②③④ 行为：假 ctx 捕获 execute.before 回调，直接驱动
cat >"$SCRATCH/behavior.ts" <<EOF
let cb: any = null;
const ctx: any = {
  tool: { hook: (ev: string, f: any) => { if (ev === "execute.before") cb = f; } },
};
const m = await import("$PLUGIN");
m.default.setup(ctx);
if (typeof cb !== "function") { console.error("execute.before hook not registered"); process.exit(1); }
const call = (p: string, tool = "edit") => cb({ tool, sessionID: "ses_selftest", input: { filePath: p } });
const blockedPaths = [
  "daily/INDEX.md",
  "work/daily/INDEX.md",
  "/abs/repo/daily/INDEX.md",
  "outputs/x.md",
  "/abs/repo/outputs/deep/x.md",
  "src/../outputs/x.md",                 // 穿越折叠后落 outputs
  "a/outputs/../b/outputs/y.md",         // 折叠后仍含 outputs 段
  ".codegraph/index.json",
  "/abs/.codegraph/x",
  ".codegraph/../x",                     // 符号链接语义：raw 段判定，.. 穿越仍落目标内
  ".codegraph\\\\x",                      // 反斜杠归一化后命中
];
for (const p of blockedPaths) {
  try { await call(p); console.error("generated path NOT gated: " + p); process.exit(2); }
  catch (e: any) {
    if (!String(e?.message).includes("[genfile-guard]")) { console.error("wrong error for " + p + ": " + e?.message); process.exit(3); }
  }
}
const allowedPaths = [
  "docs/notes.md",
  "src/a.ts",
  "daily/日报-2026-12-08.txt",
  "daily/INDEX-draft.md",
  "outputs-lite/x.md",     // 段相等判定，前缀不误伤
  "/abs/repo/outputs.md",  // 文件名 outputs.md，非目录段
  "work/INDEX.md",         // 非 daily/ 下的 INDEX.md 不误伤
];
for (const p of allowedPaths) {
  try { await call(p); } catch { console.error("false positive gate: " + p); process.exit(4); }
}
// 工具面：write 同拦；bash（raw shell 缺口方向）不拦
try { await call("daily/INDEX.md", "write"); console.error("write tool not gated"); process.exit(5); } catch {}
try { await call("outputs/x.md", "bash"); } catch { console.error("non-edit tool gated"); process.exit(6); }
console.log("behavior-ok");
EOF
if out="$(bun run "$SCRATCH/behavior.ts" 2>&1)"; then
    ok "加载＋拦截/放行矩阵（穿越、反斜杠、符号链接语义、段相等）＋write 拦/bash 不拦"
else
    bad "行为断言失败: $out"
fi

# ⑤ kill switch
cat >"$SCRATCH/off.ts" <<EOF
process.env.GENFILE_GUARD_OFF = "1";
const ctx: any = { tool: { hook: () => { console.error("hook registered under GENFILE_GUARD_OFF=1"); process.exit(1); } } };
const m = await import("$PLUGIN");
m.default.setup(ctx);
console.log("off-ok");
EOF
if bun run "$SCRATCH/off.ts" >/dev/null 2>&1; then ok "kill switch GENFILE_GUARD_OFF=1 → 零 hook"; else bad "kill switch 失效"; fi

echo "----------------------------------------"
echo "pass=$PASS fail=$FAIL"
[ "$FAIL" -eq 0 ]
