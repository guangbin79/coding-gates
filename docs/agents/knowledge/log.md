# Knowledge Log

## [2026-12-20] ingest | ocr-lint-rules
- ocr 自定义规则机制（层级/schema/glob/merge 语义）与全局 symlink 部署裁决入册；项目级原生用法与遮蔽语义在案
- Types: Decision, Strategy
## [2026-12-24] ingest | git-guard
- A1 拆层（ag-6b2cc04d-47e778）：git-guard 拆 L2 core＋L3 adapters/opencode；git-guard.md 增教训（探针型测试前提显式构造／symlink 挂载链 realpath 解析＋readlink 中间目录时序）＋验收口径六连与分层判据；index 行同步；经验层 capture 20261224-163600-d590
## [2026-12-26] ingest | formal-verify
- 双臂＋串行闸（ag-6b2f6a64-ffdbe2＋ag-6b2f7b05-3b56f2）：新建 modules/formal-verify.md——.py 双臂四态聚合（真反例 FAIL/unwinding 未完成不阻断/rc4-6 转换失败 SKIP 工具域缺口/按臂 PASS 措辞）、flock 单文件串行闸（fail-open 三路/timeout -k＋flock -o/CLI 直发绕过面在案）、unwinding 属性类别段判据防回显伪造（C 册 critical）、input() 展开爆炸与 --unwind 对策、P0 摸底数字（检出 5/5 误报 0/3、真实仓 0/5 转换失败属工具域缺口）；index 行同步
