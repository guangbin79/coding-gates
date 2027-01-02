#!/usr/bin/env bash
# sdd-plan-gate-selftest.sh — sdd-plan-gate 计划写闸自检（模式照抄 genfile-guard-selftest.sh）：
# ①合法 write/edit 放行 ②缺 Dispatch 拦且 findings 含规则号 ③kill switch 零 hook ④非计划路径不触发。
# lint 经 SDD_PLAN_GATE_LINT 指向仓内 sdd-lint/sdd-lint.sh（hermetic，不依赖部署面）。
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLUGIN="$ROOT/sdd-plan-gate/sdd-plan-gate.ts"
LINT="$ROOT/sdd-lint/sdd-lint.sh"
command -v bun >/dev/null 2>&1 || {
    echo "sdd-plan-gate-selftest: bun unavailable, abort"; exit 127
}
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/sdd-plan-gate-selftest.XXXXXX")"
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

# ①②④ 行为：假 ctx 捕获 execute.before 回调直接驱动；edit 模拟依赖盘上现文件，故 harness
# 先真实落盘合法计划再驱动 edit（钩子只模拟替换不落盘）
cat >"$SCRATCH/behavior.ts" <<EOF
import { mkdirSync, writeFileSync } from "node:fs";
process.env.SDD_PLAN_GATE_LINT = "$LINT";
let cb: any = null;
const ctx: any = { tool: { hook: (ev: string, f: any) => { if (ev === "execute.before") cb = f; } } };
const m = await import("$PLUGIN");
m.default.setup(ctx);
if (typeof cb !== "function") { console.error("execute.before hook not registered"); process.exit(1); }
const dir = "$SCRATCH/docs/superpowers/plans";
const good = "### Task 1: first\\n**Dispatch:** id: 1 | depends-on: none | accept: \`true\` | parallel-safe: no\\n";
const bad = "### Task 1: first\\n"; // 缺 **Dispatch:** 行 → [R1]
const ev = (tool: string, input: any) => cb({ tool, sessionID: "ses_selftest", input });
mkdirSync(dir, { recursive: true });
writeFileSync(dir + "/good.md", good);
// ① 合法放行：write 终态合法；edit 终态仍合法
try { await ev("write", { filePath: dir + "/new.md", content: good }); }
catch (e: any) { console.error("legal write gated: " + e?.message); process.exit(2); }
try { await ev("edit", { filePath: dir + "/good.md", oldString: "parallel-safe: no", newString: "parallel-safe: yes" }); }
catch (e: any) { console.error("legal edit gated: " + e?.message); process.exit(3); }
// ② 缺 Dispatch 拦：write 终态缺 Dispatch；edit 删掉 Dispatch 行（materialize 模拟路径）
try { await ev("write", { filePath: dir + "/bad.md", content: bad }); console.error("missing-dispatch write NOT gated"); process.exit(4); }
catch (e: any) { if (!String(e?.message).includes("[sdd-plan-gate]") || !String(e?.message).includes("[R1]")) { console.error("wrong error: " + e?.message); process.exit(5); } }
try { await ev("edit", { filePath: dir + "/good.md", oldString: good.split("\\n")[1], newString: "" }); console.error("dispatch-removing edit NOT gated"); process.exit(6); }
catch (e: any) { if (!String(e?.message).includes("[R1]")) { console.error("wrong error: " + e?.message); process.exit(7); } }
// ④ 非计划路径不触发：plans.txt 前缀、邻段目录、plans 子目录（含违规内容亦放行）
for (const p of ["$SCRATCH/docs/superpowers/plans.txt", "$SCRATCH/docs/other/x.md", dir + "/sub/deep.md"]) {
  try { await ev("write", { filePath: p, content: bad }); }
  catch { console.error("non-plan path gated: " + p); process.exit(8); }
}
// ③ kill switch：OFF=1 下 setup 注册零 hook（setup 每次调用读 env，同模块复跑即可断言）
process.env.SDD_PLAN_GATE_OFF = "1";
let cb2: any = null;
m.default.setup({ tool: { hook: (_ev: string, f: any) => { cb2 = f; } } });
if (typeof cb2 === "function") { console.error("hook registered under SDD_PLAN_GATE_OFF=1"); process.exit(9); }
console.log("behavior-ok");
EOF
if out="$(bun run "$SCRATCH/behavior.ts" 2>&1)"; then
    ok "四用例：合法 write/edit 放行＋缺 Dispatch write/edit 拦（含 [R1]）＋非计划路径不触发＋kill switch 零 hook"
else
    bad "行为断言失败: $out"
fi

echo "----------------------------------------"
echo "pass=$PASS fail=$FAIL"
[ "$FAIL" -eq 0 ]
