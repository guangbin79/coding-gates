# toolchain 工具真源

## 检索规则（单源）
- 结构化代码检索/约束验证优先 AST 级工具（ast-grep）——模式级定位（找调用点/找语法形状/约束批量改写校验）；纯文本检索用 grep；改写后必须运行测试。
- 全局 AGENTS.md 侧只留策略句（行 25），具体工具规则与欠账台账以本页为真源单源。

## 溯源
- 2026-12-28 用户裁定：全局 AGENTS.md 不放具体工具规则（时代性示例防腐家法延伸——工具名会换代，策略句不随工具亡）。
- 全局侧策略句已由任务 ag-6b3217fa 落地（行 25）；本页承接细则与台账（ag-6b321943-b89f63，Req: TOOLCHAIN-1 续）。

## 工具链欠账台账（2026-12-28 清偿落点）
- biome：linter `enabled:true`＋`rules.preset:"recommended"`（biome 2.x——`recommended` 字段已 deprecated，biome migrate 迁移为 preset）。formatter 第一档已落（ag-6b32298f-fdfb23）：`enabled:true`＋space2/lineWidth 120/double/semicolons always＋`files.includes:["**/*.ts"]`（.json 紧凑风格免连坐；linter 面随之收窄 59→20 文件，superset 绿⇒subset 绿）。选档全凭 dry-run churn 实测（禁先验）：semicolons always 3949 行 < asNeeded 4311；space2 3949 < space4 8786；width120 2537 < width80 3949。分号风格分布如实存档：语句级带分号 1074 vs 无分号 835（56.3%/43.7%），行级 60.1%/39.9%——两口径跨 40% 阈值，按行级口径落档、churn 与语句级多数派同向（always），风格统一前置债就此清偿。assist 仅关 organizeImports，三工具全关时 biome 2.6 判全 ignored rc=1 旧坑照 syntax-check.md 记载。
- tsc：**strict:true 已落地**（ag-6b32298f-fdfb23）——tsconfig `strict:true`（noImplicitAny 随 strict 隐含）＋`allowImportingTsExtensions:true`（.ts 后缀 import 仓惯例，bun 允许/tsc 需此键）。收编清单：include 八文件类型修复（syntax-check 42/batch-edit.ts 26/req-gate 14/ocr-queue-gate 14/genfile-guard 9/silicon-guard 6/policy-inject 2/upgrade-sentinel 1——实测 vs 旧台账 112 错漂移：batch-edit +2、policy-inject（83e4781 新落）+2）＋exclude 收编四项（agents-md-guard 12/settle-auto 13/gy-worktree-strategy 34/batch-edit.test 28）；类型修复 git diff --stat 429 行 ≤450 池。**余 exclude 三项池尽留档**：config-restart-nudge 58 错/git-guard 123 错/review-loop 81 错（全解 exclude 干跑 479 错基线），逐文件修后续升。修复纪律实证：全改动零运行时（纯标注＋erased 断言 as/v is 谓词/泛型实参），无 null 守卫/early-return/?? 兜底类语义翻转；插件 ctx duck-type 最小结构类型为仓内新惯例。存量漏盘顺手清偿：deploy/manifest.json 补 policy-inject 双 mounts（83e4781 部署面缺盘，base commit 实测同红）。
- shfmt：整仓清欠完成——27 个 .sh 一次性 `shfmt -w -i 4`（install.sh/tests/*/formal-verify/review-loop），全仓 `shfmt -d -i 4` 零差已入 verify 门断言；新增 .sh 须 -i 4 落盘。syntax-check.md 旧账「任何 .sh 首编即报属预期」自此失效。
- 信任模型边界（两模型并存，不算推翻 PATH-only 判例）：①syntax-check 工程条件臂 PATH-only——防「任意用户仓内容经全局 hook 注入执行」（不可信内容面，hook 内被执程序仅走 PATH，禁 node_modules/.bin）；②ts-guard pre-commit——「本仓作者自有 node_modules＋显式 commit 动作」的本地开发门（可信自有仓面，bun run check 经 package.json scripts 跑自有工具；supply chain 责任在 lockfile 审计层）。
