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
#      ⑦ccdb 臂（ag-131f66 A）：条目真语法错 FAIL 且无缺 include 指纹＋条目 flags 生效（bash 侧采裸跑输出对照 fatal 领头＝base 静默必红证据）＋无条目
#        借同目录邻居 flags（异目录条目夹具防错借）；⑧全无条目库回退裸跑照报；⑨shellcheck 去重（同指纹第二次零后缀／修复静默／复写复位再报）
#        ＋bash 臂同款；⑩EXE001 首报附 chmod hint＋同指纹去重（本机 shellcheck 0.9 不发 EXE 码，假 binary 钉语义同 ③b 先例）；⑪ruff 首报含
#        --fix hint＋同指纹去重。ccdb 夹具独立子树 tests/ccdb-tree/（模板 __CCDBROOT__ 运行时 sed 落地），禁与 flat 夹具同目录防向上查找串染
#      ⑭工程条件臂（tsproj）：tsc --noEmit -p 全工程跑只裁被编文件 error 行（stub 恒打印他文件行 TSERR-A/B：本文件行 FAIL＋他文件行不串）＋零命中静默
#        （rc≠0 无整输出兜底）＋同指纹去重；biome check 臂 FAIL＋去重＋干净静默；单缺分支（配置在、二进制缺→静默，PATH 摘 FAKEBIN_TS）
#      ⑮shfmt 格式臂（shfmtreal）：diff 形态（+/− 行）FAIL＋-w hint＋同指纹去重＋干净静默；工具错形态（真 shfmt parse 错，无 +/- 行）FAIL 零 hint（条件跑）
#        ts-tree 夹具独立子树防向上查找串染 flat「无配置」前提（ccdb-tree 同款）；stub 二进制走 PATH 注入（FAKEBIN_TS，禁 node_modules/.bin——与 PATH-only 信任裁定同构）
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
# ⑦⑧ ccdb 夹具（ag-131f66）：独立子树防向上查找串染 flat 场景的「无 ccdb」前提；模板路径 __CCDBROOT__ 运行时落地（夹具路径必须绝对）
CCDB="$SCRATCH/ccdb-tree"
cp -r "$ROOT/tests/ccdb-tree" "$CCDB"
find "$CCDB" -type f -exec sed -i "s|__CCDBROOT__|$CCDB|g" {} +
CCEMPTY="$SCRATCH/ccdb-empty"; mkdir -p "$CCEMPTY/src" "$CCEMPTY/build/linux-check"   # ⑧ 全无条目库：回退裸跑臂（build/linux-check 形态兼验）
printf '[]' > "$CCEMPTY/build/linux-check/compile_commands.json"
printf 'int main(void) { return 0 }\n' > "$CCEMPTY/src/bad2.c"
printf '#!/bin/sh\necho ok\n' > "$B/exe001.sh"   # ⑩ 无 exec 位夹具（真 shellcheck 0.9 不发 EXE 码，hint 语义由假 binary 钉）
# ⑭⑮ 夹具：ugly.sh（tab 缩进＝shfmt -i 4 必有差行且 bash -n/shellcheck 干净）；ts-tree 独立子树（防向上查找串染 flat「无配置」前提，ccdb-tree 同款纪律）；
# FAKEBIN_TS stub 走 PATH 注入（禁 node_modules/.bin——与 PATH-only 信任裁定同构）
printf '#!/bin/sh\nif true; then\n\techo tabbed\nfi\n' > "$B/ugly.sh"
printf 'if then fi\n'           > "$B/badfmt.sh"   # ⑮ 工具错形态夹具：真 shfmt parse 错（无 +/- 行→整输出单指纹零 hint）
TSTREE="$SCRATCH/ts-tree"; mkdir -p "$TSTREE/src"
for f in a-bad.mts b-bad.ts a-biome.ts c-biome.cts noerr.ts; do printf 'console.log(1)\n' > "$TSTREE/src/$f"; done
mkdir -p "$TSTREE/src dir"; printf 'console.log(1)\n' > "$TSTREE/src dir/a-bad.mts"   # 空格路径夹具：tsc 行首 token 非贪 regex 会在空格截断吞真错（R1-B1 回归）
printf 'console.log(1)\n' > "$TSTREE/src/del-biome.mts"   # 复合删竞态夹具（R2-B1 回归）：biome 建键→tsc 臂内删文件→重建→biome 须复报（早退残留键会吞）
printf '{}\n' > "$TSTREE/tsconfig.json"; printf '{}\n' > "$TSTREE/biome.json"   # 配置仅作发现与 cwd 依据（读安全），内容不构成执行入口
FAKEBIN_TS="$SCRATCH/fakebin_ts"; mkdir -p "$FAKEBIN_TS"
cat > "$FAKEBIN_TS/tsc" <<'EOF'   # 恒打印三行他文件/空格路径 error 行 exit 2：「只裁被编文件行」＋rc≠0 零命中静默＋空格路径不截断（R1-B1 回归）都靠它钉；SC_DEL_FILE 在场时删该文件＝tsc 臂内删竞态模拟（R2-B1 回归）
#!/usr/bin/env bash
[ -n "$SC_DEL_FILE" ] && rm -f "$SC_DEL_FILE"
printf '%s\n' "src/a-bad.mts(1,1): error TS9001: TSERR-A" "src/b-bad.ts(1,1): error TS9002: TSERR-B" "src dir/a-bad.mts(1,3): error TS9003: TSERR-A3"
exit 2
EOF
cat > "$FAKEBIN_TS/biome" <<'EOF'   # argv 含 a-biome.ts／del-biome.mts 才报错 exit 1，否则 exit 0
#!/usr/bin/env bash
case "$*" in *a-biome.ts*|*del-biome.mts*) printf '%s\n' "src/a-biome.ts:1:1 lint/fake ━ error TSFAKE"; exit 1 ;; esac
exit 0
EOF
cat > "$FAKEBIN_TS/shfmt" <<'EOF'   # argv 含 ugly.sh 打 diff 形态（+/− 行）exit 1，否则 exit 0
#!/usr/bin/env bash
case "$*" in *ugly.sh*) printf '%s\n' "-		echo tabbed" "+    echo tabbed"; exit 1 ;; esac
exit 0
EOF
chmod +x "$FAKEBIN_TS/tsc" "$FAKEBIN_TS/biome" "$FAKEBIN_TS/shfmt"

cat > "$SCRATCH/driver.ts" <<'EOF'
import fs from "node:fs"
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
} else if (scenario === "ccdb") {
  // ⑦（ag-131f66 断言1/2/3）：条目真语法错 FAIL 无指纹＋flags 生效＋无条目借同目录邻居 flags
  const R = process.env.SC_CCDB + "/src/"
  const r1 = await call(R + "proj.cpp")
  if (!has(r1, "FAIL")) die("ccdb 条目臂真语法错未报 FAIL（断言1）")
  if ((r1.out + r1.text).includes("No such file or directory")) die("摘要含缺 include 指纹行（断言1）")
  if (!(r1.out + r1.text).includes("expected")) die("条目 flags 未生效：缺 include 仍 fatal 领头（断言2，裸跑对照见 ⑦b）")
  const r3 = await call(R + "badnew.cpp")
  if (!has(r3, "FAIL")) die("无条目未借同目录邻居 flags（base 裸跑静默必红，断言3）")
  if ((r3.out + r3.text).includes("No such file or directory")) die("邻居臂摘要含缺 include 指纹行（借到异目录 -I 即现形）")
} else if (scenario === "ccdb2") {
  // ⑫/⑬ 评审环 R1 修复验证：两段式 -D 值保留＋邻居借 flags 不借编译器
  const R = process.env.SC_CCDB + "/src/"
  const r2 = await call(R + "twod.cpp")
  if (!has(r2, "FAIL")) die("两段式 -D 条目臂未报真语法错")
  if ((r2.out + r2.text).includes("macro names")) die("两段式 -D 值被剥：gcc 吞后随 flag 当宏名（假 FAIL 领头）")
  if (!(r2.out + r2.text).includes("expected")) die("两段式 -D 条目 flags 未生效：未报真语法错")
  if (!clean(await call(R + "bad2.c"))) die("邻居借 flags 连带 c++ 领队把 C 当 C++ 编（假 FAIL，R1-B2）")
  // R2-C-F2：非白名单 argv[0]（ccache wrapper）条目须整体弃用——wrap.cpp 判别锚在 lib/（邻居 other.cpp 仅 -I lib 救不了 cc_only.h）：
  // 条目被弃→借 lib flags 找不到 header 落指纹静默；若白名单误放行/误保留（ENOENT→probe 链接自身 -I inc flags）→真语法错 FAIL 即红
  if (!clean(await call(process.env.SC_CCDB + "/lib/wrap.cpp"))) die("非白名单 argv[0] 条目未弃用落裸跑（回退臂应静默，R2-C-F2）")
} else if (scenario === "ccdbEmpty") {
  // ⑧ 全无条目库：必须回退现状裸跑照报（.c 真语法错）
  if (!has(await call(process.env.SC_CCEMPTY + "/src/bad2.c"), "FAIL")) die("全无条目库未回退裸跑（.c 语法错应报）")
} else if (scenario === "exeHint") {
  // ⑩ EXE001 hint 语义（假 binary 钉，本机 shellcheck 0.9 不发 EXE 码）＋EXE 臂同款去重
  const r = await call("exe001.sh")
  if (!has(r, "shellcheck FAIL")) die("EXE001 未报 FAIL")
  if (!(r.out + r.text).includes("chmod +x")) die("EXE001 首报未附 chmod hint（断言5）")
  if (!clean(await call("exe001.sh"))) die("EXE001 同指纹第二次未去重（断言5）")
} else if (scenario === "dedupSh") {
  // ⑨ shellcheck 臂去重全语义：首报／第二次零后缀／修复静默／复写复位再报；bash -n 臂同款去重（断言5）
  const p = process.env.SC_ROOT_B + "/warn.sh"
  if (!has(await call(p), "shellcheck FAIL")) die("shellcheck 首报缺失")
  if (!clean(await call(p))) die("shellcheck 同指纹第二次未去重")
  fs.writeFileSync(p, '#!/bin/sh\nfoo=1\necho "$foo"\n') // 修复：指纹消失
  if (!clean(await call(p))) die("修复后应静默（指纹消失）")
  fs.writeFileSync(p, '#!/bin/sh\nfoo=1\n') // 复写同违规 → 复位后须再报
  if (!has(await call(p), "shellcheck FAIL")) die("修复后复写同违规未恢复报警（复位失效，断言5）")
  fs.writeFileSync(p, 'if then fi\n') // bash -n 臂新指纹
  if (!has(await call(p), "bash -n FAIL")) die("bash 臂新指纹未报")
  if (!clean(await call(p))) die("bash 臂同指纹第二次未去重")
} else if (scenario === "dedupRuff") {
  // ⑪ ruff 臂：首报含 --fix hint（F401 [*] fixable）＋同指纹第二次去重（断言5/6）
  const r1 = await call("viol.py")
  if (!has(r1, "ruff FAIL")) die("ruff 首报缺失")
  if (!(r1.out + r1.text).includes("ruff check --fix")) die("ruff fixable 违规未附 --fix hint（断言6）")
  if (!clean(await call("viol.py"))) die("ruff 同指纹第二次未去重（断言5）")
} else if (scenario === "tsproj") {
  // ⑭ 工程条件臂：tsc 臂只裁被编文件 error 行（stub 恒打印他文件 TSERR-B/A 证隔离）＋零命中静默（无整输出兜底）＋去重；biome 臂 FAIL＋去重＋干净静默
  const S = process.env.SC_TSTREE + "/src/"
  const r1 = await call(S + "a-bad.mts")
  if (!has(r1, "tsc FAIL")) die("tsc 工程臂未报 FAIL")
  if (!(r1.out + r1.text).includes("TSERR-A")) die("tsc 臂未裁被编文件错误行（TSERR-A 缺）")
  if ((r1.out + r1.text).includes("TSERR-B")) die("tsc 臂吞全工程输出（他文件 TSERR-B 串入）")
  const r2 = await call(S + "b-bad.ts")
  if (!has(r2, "tsc FAIL")) die("b-bad.ts 未报 tsc FAIL")
  if (!(r2.out + r2.text).includes("TSERR-B")) die("b-bad.ts 未含 TSERR-B")
  if ((r2.out + r2.text).includes("TSERR-A")) die("b-bad.ts 串入 TSERR-A")
  if (!clean(await call(S + "a-bad.mts"))) die("tsc 同指纹第二次未去重")
  const r4 = await call(process.env.SC_TSTREE + "/src dir/a-bad.mts")
  if (!has(r4, "tsc FAIL")) die("tsc 空格路径 error 行未裁（regex 空白截断回归，R1-B1）")
  if (!(r4.out + r4.text).includes("TSERR-A3")) die("tsc 空格路径行未命中（TSERR-A3 缺）")
  if (!clean(await call(process.env.SC_TSTREE + "/src dir/a-bad.mts"))) die("tsc 空格路径同指纹第二次未去重")
  // R2-B1 复合删竞态回归：biome 建键→tsc 臂内删文件（早退臂）→重建同违规→biome 须复报（早退残留键即吞报）
  const D = process.env.SC_TSTREE + "/src/del-biome.mts"
  if (!has(await call(D), "biome FAIL")) die("del-biome.mts biome 臂未建键")
  process.env.SC_DEL_FILE = D
  if (!clean(await call(D))) die("tsc 臂删竞态未静默")
  process.env.SC_DEL_FILE = ""
  fs.writeFileSync(D, "console.log(1)\n")
  if (!has(await call(D), "biome FAIL")) die("删竞态后重建同违规未复报（biome dedup 键未复位，R2-B1）")
  if (!clean(await call(S + "noerr.ts"))) die("tsc rc≠0 零命中未静默（不应落整输出兜底）")
  const r3 = await call(S + "a-biome.ts")
  if (!has(r3, "biome FAIL")) die("biome 工程臂未报 FAIL")
  if (!clean(await call(S + "a-biome.ts"))) die("biome 同指纹第二次未去重")
  if (!clean(await call(S + "c-biome.cts"))) die("biome 干净文件不静默")
  // 单缺分支：配置在（ts-tree 有 tsconfig/biome.json）、二进制缺→静默（PATH 摘 FAKEBIN_TS；剩余 PATH 若仍含真 tsc/biome 则换空目录钉死缺失）
  const noFake = process.env.PATH!.split(":").filter((d) => d !== process.env.SC_FAKEBIN_TS)
  const findable = (n: string) => noFake.some((d) => { try { return fs.statSync(d + "/" + n).isFile() } catch { return false } })
  process.env.PATH = findable("tsc") || findable("biome") ? "/nonexistent-sc-empty" : noFake.join(":")
  if (!clean(await call(S + "noerr.ts"))) die("配置在二进制缺未静默（单缺分支）")
} else if (scenario === "shfmtreal") {
  // ⑮ shfmt 格式臂：diff 形态（+/− 行）FAIL＋-w hint＋去重＋干净静默；工具错形态（真 shfmt parse 错，无 +/- 行）FAIL 零 hint（条件跑）
  const r = await call("ugly.sh")
  if (!has(r, "shfmt FAIL")) die("shfmt 格式差（diff 形态）未报 FAIL")
  if (!(r.out + r.text).includes("shfmt -w -i 4")) die("shfmt diff 臂未附 -w fix hint")
  if (!clean(await call("ugly.sh"))) die("shfmt 同指纹第二次未去重")
  if (!clean(await call("good.sh"))) die("shfmt 干净文件不静默")
  if (process.env.SC_HAS_REAL_SHFMT === "1") {   // 真 shfmt 在场才跑（③d 条件先例）；v3.15 实测 parse 错 rc=1，插件按 +/- 形态判零 hint
    process.env.PATH = process.env.SC_REAL_PATH!
    const r2 = await call("badfmt.sh")
    if (!has(r2, "shfmt FAIL")) die("shfmt 工具错形态未报 FAIL")
    if ((r2.out + r2.text).includes("fix hint")) die("shfmt 工具错形态不应附 hint")
  }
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
# ⑩ EXE001 emission（SC_FAKE_EXE=1）同法钉 hint 语义——本机 shellcheck 0.9 对无 exec 位夹具恒 rc=0 不发 EXE 码（2026-12-16 实测）
FAKEBIN="$SCRATCH/fakebin"; mkdir -p "$FAKEBIN"
printf '#!/usr/bin/env bash\n[ "$SC_FAKE_EXE" = 1 ] && printf %%s "exe001.sh:1:1: warning: Script has a shebang but no executable bits... [EXE001]\\n" >&2\nexit "$SC_FAKE_EXIT"\n' > "$FAKEBIN/shellcheck"; chmod +x "$FAKEBIN/shellcheck"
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

# ⑦/⑧ ccdb 臂＋⑨/⑩/⑪ 反射去重（ag-131f66）：⑦b 裸跑对照＝base 降噪静默的必红证据（缺 include fatal 领头）
if command -v node >/dev/null 2>&1 && { command -v c++ >/dev/null 2>&1 || command -v g++ >/dev/null 2>&1 || command -v clang++ >/dev/null 2>&1; }; then
  bare="$(cd "$CCDB" && for c in c++ g++ clang++; do command -v "$c" >/dev/null 2>&1 || continue; "$c" -fsyntax-only src/proj.cpp 2>&1; break; done || true)"
  case "$bare" in *"No such file or directory"*) ok "⑦b 裸跑对照：缺 include fatal 领头（base 必红证据，断言2 对比臂）";; *) bad "⑦b: 裸跑对照未现缺 include 指纹: $bare";; esac
  export SC_CCDB="$CCDB" SC_CCEMPTY="$CCEMPTY"
  if out="$(run_drv ccdb)"; then ok "⑦ ccdb 条目真语法错 FAIL 无指纹＋flags 生效＋无条目借同目录邻居"; else bad "⑦: $out"; fi
  if out="$(run_drv ccdb2)"; then ok "⑫⑬ 两段式 -D 值保留＋邻居仅借 flags 不借编译器"; else bad "⑫⑬: $out"; fi
  if out="$(run_drv ccdbEmpty)"; then ok "⑧ 全无条目库回退裸跑照报（.c）"; else bad "⑧: $out"; fi
else
  ok "⑦⑧ c++ 族缺失，skip"
fi
if command -v ruff >/dev/null 2>&1; then
  if out="$(run_drv dedupRuff)"; then ok "⑪ ruff 首报含 --fix hint＋同指纹第二次去重"; else bad "⑪: $out"; fi
else
  ok "⑪ ruff 缺失，skip"
fi
if out="$(SC_FAKE_EXE=1 SC_FAKE_EXIT=1 PATH="$FAKEBIN:$PATH" run_drv exeHint)"; then ok "⑩ EXE001 首报附 chmod hint＋同指纹去重（假 binary 钉语义）"; else bad "⑩: $out"; fi
if command -v shellcheck >/dev/null 2>&1; then
  if out="$(run_drv dedupSh)"; then ok "⑨ shellcheck 去重（二写零后缀／修复静默／复写复位再报）＋bash 臂同款"; else bad "⑨: $out"; fi
else
  ok "⑨ 真 shellcheck 缺失，skip"
fi

# ⑭/⑮ 工程条件臂＋shfmt 格式臂（stub PATH 注入无条件跑；真 shfmt 附加断言沿 ③d 条件跑先例——SC_HAS_REAL_SHFMT 门控在 driver 内）
export SC_TSTREE="$TSTREE" SC_FAKEBIN_TS="$FAKEBIN_TS" SC_REAL_PATH="$PATH"
if command -v shfmt >/dev/null 2>&1; then export SC_HAS_REAL_SHFMT=1; else export SC_HAS_REAL_SHFMT=0; fi
if out="$(PATH="$FAKEBIN_TS:$PATH" run_drv tsproj)"; then ok "⑭ tsc/biome 工程条件臂（只裁被编文件行＋零命中静默＋去重＋biome 臂＋单缺分支）"; else bad "⑭: $out"; fi
if out="$(PATH="$FAKEBIN_TS:$PATH" run_drv shfmtreal)"; then ok "⑮ shfmt 格式臂（diff FAIL＋-w hint＋去重＋干净静默＋工具错形态零 hint）"; else bad "⑮: $out"; fi

if bun run "$SCRATCH/off.ts" >/dev/null 2>&1; then ok "④ kill switch SYNTAX_CHECK_OFF=1 → 零 hook"; else bad "④ kill switch 失效"; fi

echo "----------------------------------------"
echo "pass=$PASS fail=$FAIL"
[ "$FAIL" -eq 0 ]
