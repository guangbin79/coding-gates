#!/usr/bin/env bash
# syntax-check-selftest.sh — syntax-check 插件自检（模式照抄 silicon-guard-selftest.sh）
# 驱动机制：bash 包 bun TS driver 子进程加载插件导出、伪造 edit/write 事件上下文直接调 hook、断言结果——不起真 opencode 会话
# 断言：①server cwd≠工作区根时相对路径按 session root 解析不出假 FAIL（A/good.sh 故意坏语法：若误回落 cwd 即红，非空洞过）
#      ①b session 仅 directory 无 location 的中间兜底链
#      ①c session 查询炸 → 回落 cwd（fail-open，按 FAIL 输出里的解析路径判定目标，非空洞过）
#      ②语法坏 .py 报 python syntax FAIL（input.path 与 input.filePath 两臂都断言）
#      ③bash -n 语法错 FAIL；shellcheck 非零即 FAIL（-S warning 二钉：假 binary 钉 exit 1=FAIL、exit 0=静默、exit≥2=FAIL）、
#        真 shellcheck info 级（SC2086）静默＋warning 级（SC2034）报 FAIL、ruff 违规报 FAIL（工具缺失 skip 不红）
#      ④SYNTAX_CHECK_OFF=1 → 零 hook；正向断言一律要求 output 与 content 双字段同时带摘要（2.5.1 实测缺一则模型不可见）
#      ⑤七语言层：.mjs/.cjs(node --check)、.ts·mts·cts(bun build --no-bundle)、.c(cc→gcc→clang)、.cpp·cc·cxx(c++→g++→clang++) -fsyntax-only——好夹具（含 bun 缺模块 import、
#        C 缺 include 指纹降噪、嵌套伴生）全静默、坏夹具各层 FAIL；⑥probe 全缺（stubbin 去 node/bun/cc 族，bun driver 钉绝对路径）：对应层静默、.sh/.py 照常、闸不崩
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLUGIN="$ROOT/syntax-check/syntax-check.ts"
command -v bun >/dev/null 2>&1 || { echo "syntax-check-selftest: bun unavailable, abort"; exit 127; }
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/syntax-check-selftest.XXXXXX")"
trap 'rm -rf "$SCRATCH"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "ok: $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL: $1"; }

A="$SCRATCH/a"; B="$SCRATCH/b"   # A=driver/server cwd（≠工作区根），B=会话工作区根
mkdir -p "$A" "$B"
printf '#!/bin/sh\necho ok\n'    > "$B/good.sh"    # 须真净：无 shebang 会吃 SC2148(error)，二钉后 exit 1 即 FAIL，①/①b 误红
printf '#!/bin/sh\nfoo="a b"\necho $foo\n' > "$B/info.sh"  # 真 shellcheck -S warning → SC2086(info) 被过滤，exit 0 静默（注意 echo $foo 无赋值时是 SC2154 warning，非 info）
printf '#!/bin/sh\nfoo=1\n'          > "$B/warn.sh"  # 真 shellcheck -S warning → SC2034(warning)，exit 1 FAIL
printf 'if then fi\n'           > "$B/bad.sh"     # bash -n 语法错
printf 'print("hi")\n'          > "$B/good.py"
printf 'import os\nx = no_such_name\n' > "$B/viol.py"  # ruff F401+F821 违规
printf 'def f(:\n'              > "$B/bad.py"
printf '\xef\xbb\xbfprint("bom ok")\n' > "$B/bom.py"  # UTF-8 BOM：真解释器/ruff 都收，wrapper 不得假 FAIL
# 七语言层夹具（2026-12-15 本机实测钉死：node v24 / bun 1.3.14 / gcc 9.5；好夹具须真净——任一误 FAIL 触发停手条件）
printf 'console.log(1)\n' > "$B/good.mjs";  printf 'const x = ;\n' > "$B/bad.mjs"
printf 'console.log(1)\n' > "$B/good.cjs";  printf 'const x = ;\n' > "$B/bad.cjs"
printf 'import { readFileSync } from "node:fs"\nconst n: number = readFileSync.length\nconsole.log(n)\n' > "$B/good.ts"
printf 'enum E { A, B }\nconst e: E = E.A\nconsole.log(e)\n' > "$B/enum.ts"
printf 'import { foo } from "./no-such-module"\nconsole.log(foo)\n' > "$B/missimp.ts"   # bun 不解析依赖：rc=0 静默
printf 'const x: number = 1\n' > "$B/good.mts"; printf 'const x: number = 1\n' > "$B/good.cts"
printf 'const x: number =\n' > "$B/bad.ts"
printf 'int main(void) { return 0; }\n' > "$B/good.c";  printf 'int main(void) { return 0 }\n' > "$B/bad.c"
printf '#include "no_such_header.h"\nint main(void) { return 0; }\n' > "$B/incmiss.c"   # 仅缺 include：全指纹→降噪静默
printf 'int main(void) { return 0 }\n#include "no_such_header.h"\n' > "$B/synerr_before_incmiss.c"  # 语法错置缺 include 前两类齐报→FAIL（反序被 fatal 截断属预期静默）
printf '#include "lvl1.h"\nint main(void) { return 0; }\n' > "$B/nested.c"              # 嵌套伴生 "In file included from" 不参与裁定
printf '#include "no_such_lvl2.h"\n' > "$B/lvl1.h"
printf 'int main() { int x = 1; return x; }\n' > "$B/good.cpp"  # C++14 兼容语法（host 默认 -std 上限边界，README 记账）
printf 'int main() { return 0 }\n' > "$B/bad.cpp"
printf 'if then fi\n'           > "$A/good.sh"    # cwd 侧坏语法 .sh：回落 cwd 即触发 bash -n FAIL，用来抓住「假 FAIL」与解析错向
printf 'def f(:\n'              > "$A/bad.py"     # fail-open 场景：回落 cwd 命中它才报且路径可辨

cat > "$SCRATCH/driver.ts" <<'EOF'
const [scenario] = process.argv.slice(2)
if (scenario === "failopen") process.env.SC_SESSION_EXPLODE = "1" // driver 侧自设，免除 bash env 前缀传递歧义
let cb: any = null
const ctx: any = {
  tool: { hook: (_ev: string, f: any) => { cb = f } },
  session: { get: async () => {
    if (process.env.SC_SESSION_EXPLODE === "1") throw new Error("boom")
    return process.env.SC_SESSION_SHAPE === "directory"
      ? { directory: process.env.SC_ROOT_B } // 无 location：走 s.directory 中间兜底
      : { location: { directory: process.env.SC_ROOT_B } }
  } },
}
const m = await import(process.env.SC_PLUGIN!)
await m.default.setup(ctx)
const call = async (path: string, tool = "edit", useFilePath = false) => {
  const input: any = useFilePath ? { filePath: path } : { path }
  const result: any = { output: "ok", content: [{ type: "text", text: "ok" }] }
  await cb({ status: "completed", tool, sessionID: "ses_selftest", input, result })
  return { out: String(result.output), text: String(result.content[0].text) } // 双字段分开断言
}
const has = (r: any, m: string) => r.out.includes(m) && r.text.includes(m)
const clean = (r: any) => !r.out.includes("[syntax-check]") && !r.text.includes("[syntax-check]")
const die = (msg: string) => { console.error(msg); process.exit(2) }
if (scenario === "resolve") {
  // cwd=A 有坏语法 good.sh：未按 session root=B 解析而回落 cwd 时会报 bash -n FAIL
  if (!clean(await call("good.sh"))) die("相对路径未按 session root 解析（假 FAIL 或错向回落）")
} else if (scenario === "scendir") {
  if (!clean(await call("good.sh"))) die("session 仅 directory 无 location 时兜底链断") // 断链→回落 cwd→A/good.sh 坏语法即红
} else if (scenario === "failopen") {
  const r = await call("bad.py")
  const aPath = process.env.SC_ROOT_A + "/bad.py"
  if (!(has(r, "python syntax FAIL") && r.text.includes(aPath))) die("session 查询炸后未回落 cwd（fail-open 断或错向 B）")
} else if (scenario === "pysyntax") {
  if (!has(await call("bad.py"), "python syntax FAIL")) die("语法坏 .py 未报 python syntax FAIL")
} else if (scenario === "pysyntax_fp") {
  if (!has(await call("bad.py", "edit", true), "python syntax FAIL")) die("input.filePath 臂失效")
} else if (scenario === "writetool") {
  if (!has(await call("bad.py", "write"), "python syntax FAIL")) die("write 工具事件未进检查（2.5.1 write=args.path 形态）")
} else if (scenario === "shsyntax") {
  if (!has(await call("bad.sh"), "bash -n FAIL")) die("bash -n 语法错未报 FAIL")
} else if (scenario === "pybom") {
  if (!clean(await call("bom.py"))) die("BOM .py 假 FAIL（wrapper 须用 utf-8-sig）")
} else if (scenario === "shellcheck2") {
  if (!has(await call("good.sh"), "shellcheck FAIL")) die("shellcheck exit≥2 未报 FAIL")
} else if (scenario === "shellcheck1") {
  if (!has(await call("good.sh"), "shellcheck FAIL")) die("shellcheck exit 1 未报 FAIL（二钉非零即报）")
} else if (scenario === "shellcheck0") {
  if (!clean(await call("good.sh"))) die("shellcheck exit 0 未静默")
} else if (scenario === "shellcheckreal") {
  if (!has(await call("warn.sh"), "shellcheck FAIL")) die("真 shellcheck warning 级（SC2034）未报 FAIL")
  if (!clean(await call("info.sh"))) die("真 shellcheck info 级（SC2086）未被 -S warning 过滤")
} else if (scenario === "ruff") {
  if (!has(await call("viol.py"), "ruff FAIL")) die("ruff 违规未报 FAIL")
  if (!clean(await call("good.py"))) die("ruff 干净 .py 不静默")
} else if (scenario === "langs") {
  for (const f of ["good.sh", "good.py", "good.mjs", "good.cjs", "good.ts", "enum.ts", "missimp.ts", "good.mts", "good.cts", "good.c", "good.cpp", "incmiss.c", "nested.c"]) // 七层好夹具全静默（A2/A3/A8）
    if (!clean(await call(f))) die(f + " 好夹具假 FAIL（停手级）")
  for (const f of ["bad.sh", "bad.py", "bad.mjs", "bad.cjs", "bad.ts", "bad.c", "bad.cpp", "synerr_before_incmiss.c"])
    if (!has(await call(f), "FAIL")) die(f + " 坏夹具未报 FAIL")
} else if (scenario === "nolang") {
  for (const f of ["bad.mjs", "bad.ts", "bad.c", "bad.cpp"]) // probe 全缺：对应层静默（A4）
    if (!clean(await call(f))) die(f + " 裁决器缺失时应静默跳过")
  if (!has(await call("bad.sh"), "bash -n FAIL")) die("stubbin 下 .sh 层失效")
  if (!has(await call("bad.py"), "python syntax FAIL")) die("stubbin 下 .py 层失效")
} else if (scenario === "race") {
  // 假件钉写后即删竞态静默（终闸 B 册 F1/F2）：cc 两行缺文件形态（指纹含 no input files 第二行）、node MODULE_NOT_FOUND
  if (!clean(await call("bad.c"))) die("gcc 两行缺文件形态应落指纹静默（假 FAIL）")
  if (!clean(await call("bad.mjs"))) die("node MODULE_NOT_FOUND 应落静默（假 FAIL）")
}
console.log("scenario-ok:" + scenario)
EOF

cat > "$SCRATCH/off.ts" <<'EOF'
process.env.SYNTAX_CHECK_OFF = "1";
const ctx: any = { tool: { hook: () => { console.error("hook registered under SYNTAX_CHECK_OFF=1"); process.exit(1); } } };
const m = await import(process.env.SC_PLUGIN!);
await m.default.setup(ctx);
console.log("off-ok");
EOF

export SC_PLUGIN="$PLUGIN" SC_ROOT_A="$A" SC_ROOT_B="$B"
run_drv() { (cd "$A" && bun run "$SCRATCH/driver.ts" "$1" 2>&1); }   # driver cwd=A（server cwd≠工作区根）

if out="$(run_drv resolve)";     then ok "① 相对路径按 session root 解析（server cwd≠工作区根，无假 FAIL）"; else bad "①: $out"; fi
if out="$(SC_SESSION_SHAPE=directory run_drv scendir)"; then ok "①b session 仅 directory 中间兜底"; else bad "①b: $out"; fi
if out="$(run_drv failopen)";    then ok "①c session 查询炸回落 cwd（fail-open，路径可辨）"; else bad "①c: $out"; fi
if out="$(run_drv pysyntax)";    then ok "② 语法坏 .py（input.path）报 python syntax FAIL"; else bad "②: $out"; fi
if out="$(run_drv pysyntax_fp)"; then ok "②b input.filePath 臂报 python syntax FAIL"; else bad "②b: $out"; fi
if out="$(run_drv writetool)";   then ok "②c write 工具事件（args.path）进检查"; else bad "②c: $out"; fi
if out="$(run_drv shsyntax)";    then ok "③a bash -n 语法错报 FAIL"; else bad "③a: $out"; fi
if out="$(run_drv pybom)";       then ok "③a2 UTF-8 BOM .py 不假 FAIL（utf-8-sig）"; else bad "③a2: $out"; fi

# ③ 非零即 FAIL 语义用假 shellcheck 钉死（不依赖真工具版本行为）；真工具在场再加测 -S warning 分级
FAKEBIN="$SCRATCH/fakebin"; mkdir -p "$FAKEBIN"
printf '#!/usr/bin/env bash\nexit "$SC_FAKE_EXIT"\n' > "$FAKEBIN/shellcheck"; chmod +x "$FAKEBIN/shellcheck"
# ⑤b 竞态假件（终闸 B 册 F1/F2）：cc 两行缺文件形态／node MODULE_NOT_FOUND——指纹静默臂钉死，FAIL 臂由真件 langs 覆盖
FAKEBIN2="$SCRATCH/fakebin2"; mkdir -p "$FAKEBIN2"
cat > "$FAKEBIN2/cc" <<'EOF'
#!/usr/bin/env bash
printf 'gcc: error: %s: No such file or directory\n' "$*" >&2
printf 'gcc: fatal error: no input files\ncompilation terminated.\n' >&2
exit 1
EOF
cat > "$FAKEBIN2/node" <<'EOF'
#!/usr/bin/env bash
printf 'Error: Cannot find module %s\n' "$*" >&2
exit 1
EOF
chmod +x "$FAKEBIN2/cc" "$FAKEBIN2/node"
if out="$(SC_FAKE_EXIT=2 PATH="$FAKEBIN:$PATH" run_drv shellcheck2)"; then ok "③b shellcheck exit≥2 报 FAIL（假 binary 钉语义）"; else bad "③b: $out"; fi
if out="$(SC_FAKE_EXIT=1 PATH="$FAKEBIN:$PATH" run_drv shellcheck1)"; then ok "③b2 shellcheck exit 1 报 FAIL（假 binary 钉二钉语义）"; else bad "③b2: $out"; fi
if out="$(SC_FAKE_EXIT=0 PATH="$FAKEBIN:$PATH" run_drv shellcheck0)"; then ok "③c shellcheck exit 0 静默（假 binary 钉语义）"; else bad "③c: $out"; fi
if command -v shellcheck >/dev/null 2>&1; then
  if out="$(run_drv shellcheckreal)"; then ok "③d 真 shellcheck -S warning：info（SC2086）静默＋warning（SC2034）FAIL"; else bad "③d: $out"; fi
else
  ok "③d 真 shellcheck 缺失，skip"
fi
if command -v ruff >/dev/null 2>&1; then
  if out="$(run_drv ruff)"; then ok "③e ruff 违规报 FAIL＋干净 .py 静默"; else bad "③e: $out"; fi
else
  ok "③e ruff 缺失，skip"
fi

# ⑤/⑥ 七语言层（2026-12-15 扩展）：bun 已由顶部门控保证，node 与 cc 族任一在位才跑 langs；nolang 用 stubbin symlink PATH 去 node/bun/cc 族（bun driver 钉绝对路径，沿 install_sandbox §7 先例）
if command -v node >/dev/null 2>&1 && { command -v cc >/dev/null 2>&1 || command -v gcc >/dev/null 2>&1 || command -v clang >/dev/null 2>&1; }; then
  if out="$(run_drv langs)"; then ok "⑤ 七层好夹具静默＋坏夹具 FAIL（含缺模块 import/缺 include 降噪/嵌套伴生/synerr 前置）"; else bad "⑤: $out"; fi
else
  ok "⑤ node 或 cc 族缺失，skip"
fi
STUBBIN="$SCRATCH/stubbin"; mkdir -p "$STUBBIN"
for t in bash shellcheck python3; do command -v "$t" >/dev/null 2>&1 && ln -s "$(command -v "$t")" "$STUBBIN/$t"; done
if out="$(cd "$A" && PATH="$STUBBIN" "$(command -v bun)" run "$SCRATCH/driver.ts" nolang 2>&1)"; then ok "⑥ probe 全缺（stubbin）：.mjs/.ts/.c/.cpp 静默＋.sh/.py 照常＋闸不崩"; else bad "⑥: $out"; fi
if out="$(PATH="$FAKEBIN2:$PATH" run_drv race)"; then ok "⑤b 假件钉竞态静默（gcc 两行缺文件形态＋node MODULE_NOT_FOUND）"; else bad "⑤b: $out"; fi

if bun run "$SCRATCH/off.ts" >/dev/null 2>&1; then ok "④ kill switch SYNTAX_CHECK_OFF=1 → 零 hook"; else bad "④ kill switch 失效"; fi

echo "----------------------------------------"
echo "pass=$PASS fail=$FAIL"
[ "$FAIL" -eq 0 ]
