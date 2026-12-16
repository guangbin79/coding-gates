# syntax-check 裁决器选型纪律

## 教训
- node --check 禁入 TS 层：node v24 对合法 .ts 恒 rc=1（好文件也灭），只能裁 .mjs/.cjs（2026-12-15 ag-24c8ee 实测三姿势全灭）。
- tsc 臂不可出：tsc 无纯语法模式，noResolve 下仍查 import resolve——缺 bun 机器必假 FAIL（评审 P1 BLOCKER 证伪，2026-12-15）。TS 层裁决器只钉 bun build --no-bundle：不解析依赖（缺模块 import rc=0）零误报，enum/类型注解/.mts/.cts 全收。
- C/C++ 降噪口径钉死：仅含 "error:" 的行参与裁定（"In file included from" 伴生行不参与）；裁定行全命中缺 include 指纹（gcc "No such file or directory" ∪ clang "file not found"，宽松指纹兼吞写后即删竞态）→静默，任一非指纹→FAIL；无裁定行 rc≠0 按原样 FAIL、空输出静默同 fail-open。
- 夹具顺序敏感：语法错置于缺 include 之前两类齐报（FAIL），反序被 fatal 截断只剩指纹（预期静默）——selftest 夹具顺序钉死勿动。
- 好夹具须 host 默认 std 兼容（g++-9 默认 gnu++14：std::optional 好文件 rc=1）；-std 顶格不做——老 gcc "unrecognized -std" 反噬，README 记边界。
- probe 链形态：firstRun 对 null（缺/不可执行/超时）试下一个，全 null 该层静默；扩展名筛 `$` 锚定防吞（\.c$ 不吃 .cc/.cxx）。
- ccdb 臂（ag-131f66）：被检目录向上逐级找 compile_commands.json（各级兼看相邻 build/linux-check 类子目录）；条目按 realpath 归一化一次比对（禁递归展开 symlink 链），json 按 mtime 缓存；flags 仅留 -I/-isystem/-include/-D/-std（-o 连值、-c、被检文件剥掉），两段式续值 -I/-isystem/-include/-D 都要带（`-D FOO` 剥值＝gcc 吞后随 flag 当宏名→干净文件假 FAIL，评审环 R1-B3）；本文件无条目借同目录邻居 flags（异目录条目禁借），邻居**仅借 flags 不借编译器**（借 c++ 领队编 .c＝假 FAIL，R1-B2）；全无条目回退现状裸跑，cFail 口径一字不动；条目编译器领队走 firstRun（10s 预算共享不变），argv[0] 全 token 白名单（禁一切路径形态，repo 内容不得静默决定 hook 内被执程序，R1-C1/R2-B-W1-C-F1 实证 ./x/gcc、含空格路径同洞；三元组前缀＋-12 版本尾放行版本化/交叉工具链防静默降级；ccache 等 wrapper 条目弃用落裸跑 flags 兜底）。
- ccdb 已知边界（评审环 R1 留痕）：条目内相对路径 -I/-include 相对 server cwd 而非 entry.directory——落缺 include 指纹静默方向（少报不错报），生成器侧 absolute 路径免役；「build/linux-check 类子目录」按规格钉死字面路径，build/out 等惯例目录不探测（fail-open）。
- 反射去重（ag-131f66 B）：ruff/shellcheck/bash 三臂同款——同文件＋同违规指纹第二次起零后缀（进程内存 Map，file+arm 分键）；每次全量置换指纹集＋工具干净退出即删除键＝指纹消失复位（修复后复写同违规会再报）；无违规形态行（工具错）退整输出单指纹照报不吞（二钉语义）。指纹行：shellcheck 取 SC/EXE 码行（caret 格式与 gcc 方括号格式，URL 行 wiki/SCxxxx 不命中）；ruff 取代码行/`-->` 定位行（full 与 concise 两种格式同命中，默认 full 格式 0.17 实测）；bash -n 取全输出。EXE001/002/004 首报附 chmod hint（非编辑可解）、ruff `[*]` 附 --fix hint，只提示不自动执行。
- shellcheck 0.9.0 对无 exec 位 .sh 恒 rc=0 不发 EXE001（2026-12-16 实测，-S style 也不发）——EXE hint 语义用假 binary 钉（FAKEBIN SC_FAKE_EXE 先例 ③b）。
- ccdb 夹具隔离：compile_commands 夹具独立子树（tests/ccdb-tree/，模板路径 __CCDBROOT__ 由 selftest sed 落地为运行时绝对路径），禁与 flat 夹具同目录——被检文件向上查找会串染 flat 场景的「无 ccdb」前提；夹具 header 仅经条目 -I 可解析且 include 先于真语法错（裸跑 fatal 在缺 header 被降噪静默，反序则断言失效）。
- selftest 好夹具须改前本机实测钉死（停手条件：任一好夹具误 FAIL 即停）；probe 全缺场景用 stubbin symlink PATH 去 node/bun/cc 族、bun driver 钉绝对路径（driver 自身要靠 bun 跑）。

## 验收口径
- `bash tests/syntax-check-selftest.sh` 全绿＋`bash tests/install_sandbox.sh` 25 项绿为 syntax-check/install.sh 变更最小门；好夹具静默是硬断言（假 FAIL 即停手上报）。
