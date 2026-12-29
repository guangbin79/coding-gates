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
## [2026-12-28] ingest | toolchain
- 工具真源迁入＋欠账清偿（ag-6b321943-b89f63）：新建 modules/toolchain.md——检索规则单源（结构化/约束验证优先 ast-grep、纯文本 grep、改写后必须跑测试）＋溯源（2026-12-28 用户裁定全局 AGENTS.md 不放具体工具规则，策略句 ag-6b3217fa 已落地行 25）＋欠账台账（biome 第一档 preset:"recommended" 落点、tsc 阶梯两档实测 112/104 错超池保持 strict:false 记因、shfmt 27 文件清欠完成、PATH-only 与 pre-commit 两信任模型边界）；shfmt 整仓 -i 4 清欠＋biome linter 开闸 20 处修复＋ts-guard pre-commit 新组件（hooksPath 目录链共存形态）＋selftest 三断言＋install.sh 第 19 目标＋components/README 同步；index 行同步
## [2026-12-28] ingest | policy-inject
- 会话启动注入组件（ag-6b322443-03b317）：policy.md 策略正文逐字落盘（承接 AGENTS.md 行 25 检索策略句撤除前的全局软面辐射，真源 modules/toolchain.md）＋policy-inject.ts 单钩子最小面（memory 插件 stable 线 session.hook("context") 先例；每会话一次 sid 去重；[policy] 前缀；读时读证免重装即时生效）＋realpathSync 工件自定位（review-loop-trigger 同款，symlink 部署解回仓内真身）＋fail-open 三路（payload drift/读失败/legacy ctx 静默跳过禁掀 server）＋POLICY_INJECT_OFF=1 零 hook；install.sh 第 20 目标双链（$PLUGINS 根插件＋$PLUGINS/policy-inject/policy.md 部署面）＋selftest 四断言（注册/注入全文/kill switch/读时读证＋symlink 部署形态）＋README/components/log 同步（无独立 module 页，index 不增行）
## [2026-12-28] ingest | toolchain
- strict 收编＋formatter 第一档（ag-6b32298f-fdfb23）：tsconfig strict:true＋allowImportingTsExtensions（.ts 后缀 import 仓惯例）——include 八文件＋exclude 收编四项（agents-md-guard/settle-auto/gy-worktree-strategy/batch-edit.test），类型修复 429 行 ≤450 池，余 exclude 三项（config-restart-nudge 58/git-guard 123/review-loop 81）池尽留档；全改动零运行时（纯标注＋erased 断言），插件 ctx duck-type 最小结构类型成仓内惯例；biome formatter enabled（space2/width120/double/semicolons always）＋files.includes 钉 .ts（linter 面 59→20 收窄），选档全凭 churn 实测；台账数字漂移教训：goal 基线「include strict 干跑零错误」已失实（实为 108 错/8 文件）——台账数字须当场重测方可用；deploy/manifest.json 补 policy-inject 双 mounts（83e4781 存量漏盘，base 同红实证）；index 行同步
## [2026-12-29] ingest | rules-carrier
- 组件规则随组件迁移落地：全局 AGENTS.md 组件耦合契约（req-discipline/worktree/review-loop/推送预授权/mcp-shell）改由 policy-inject 卡片承载＋六详解页迁入本仓（req-discipline/worktree/review-loop/review-loop-philosophy/mcp-shell/guards）；skill 档（wait/handoff/agora/project-compound/经验记忆）随各自组件/skill 面
- Types: Decision, Strategy
