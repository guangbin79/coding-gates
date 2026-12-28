# Knowledge Log

## [2026-12-20] ingest | ocr-lint-rules
- ocr 自定义规则机制（层级/schema/glob/merge 语义）与全局 symlink 部署裁决入册；项目级原生用法与遮蔽语义在案
- Types: Decision, Strategy
## [2026-12-24] ingest | git-guard
- A1 拆层（ag-6b2cc04d-47e778）：git-guard 拆 L2 core＋L3 adapters/opencode；git-guard.md 增教训（探针型测试前提显式构造／symlink 挂载链 realpath 解析＋readlink 中间目录时序）＋验收口径六连与分层判据；index 行同步；经验层 capture 20261224-163600-d590
## [2026-12-26] ingest | formal-verify
- 双臂＋串行闸（ag-6b2f6a64-ffdbe2＋ag-6b2f7b05-3b56f2）：新建 modules/formal-verify.md——.py 双臂四态聚合（真反例 FAIL/unwinding 未完成不阻断/rc4-6 转换失败 SKIP 工具域缺口/按臂 PASS 措辞）、flock 单文件串行闸（fail-open 三路/timeout -k＋flock -o/CLI 直发绕过面在案）、unwinding 属性类别段判据防回显伪造（C 册 critical）、input() 展开爆炸与 --unwind 对策、P0 摸底数字（检出 5/5 误报 0/3、真实仓 0/5 转换失败属工具域缺口）；index 行同步
## [2026-12-27] ingest | formal-verify
- FAIL 落盘语义（ag-6b30f39d-202f76）：6 FAIL 臂完整输出写 <cwd>/.review-loop/formal-verify-<basename≤64字符>-<epoch秒>.log＋判定行尾附「完整输出: <path>」；noclobber 原子开失败重掷 -N 防覆盖（B 册 64 路并行实锤丢内容→原子性修复）；basename 截 64 防 NAME_MAX 恒败；fail-open stderr 单行（子壳压 shell 层重定向诊断）；PASS/SKIP 零写入；index 行同步
## [2026-12-28] ingest | syntax-check
- 工程条件臂＋shfmt 臂＋TS 工具链（ag-6b320eb2-27f1b3）：syntax-check.md 增四教训——工程条件臂放行口径收窄（tsc nearest-config＋只裁被编文件 error 行＋零命中复位静默显式绕整输出兜底）、PATH-only 信任边界（R1-C1 延伸：tsc/biome 仅走 PATH 禁 node_modules/.bin，config 只作发现与 cwd）、ts-tree 夹具隔离＋stub 钉法（tsc stub 恒打印他文件行一石二鸟；shfmt v3.15 parse 错 rc=1 按输出形态判）、欠账台账（biome 规则集空＝渐进开闸／tsc 存量 11 文件精准 exclude／shfmt -i 4 存量欠账任何 .sh 首编即报属预期）；index 行同步
