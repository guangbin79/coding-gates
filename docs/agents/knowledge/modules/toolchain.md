# toolchain 工具真源

## 检索规则（单源）
- 结构化代码检索/约束验证优先 AST 级工具（ast-grep）——模式级定位（找调用点/找语法形状/约束批量改写校验）；纯文本检索用 grep；改写后必须运行测试。
- 全局 AGENTS.md 侧只留策略句（行 25），具体工具规则与欠账台账以本页为真源单源。

## 溯源
- 2026-12-28 用户裁定：全局 AGENTS.md 不放具体工具规则（时代性示例防腐家法延伸——工具名会换代，策略句不随工具亡）。
- 全局侧策略句已由任务 ag-6b3217fa 落地（行 25）；本页承接细则与台账（ag-6b321943-b89f63，Req: TOOLCHAIN-1 续）。

## 工具链欠账台账（2026-12-28 清偿落点）
- biome：第一档落点＝`linter enabled:true`＋`rules.preset:"recommended"`（biome 2.x——`recommended` 字段已 deprecated，biome migrate 迁移为 preset）；formatter/assist 保持 disabled（assist 仅关 organizeImports，三工具全关时 biome 2.6 判全 ignored rc=1 旧坑照 syntax-check.md 记载）。实测违规 20 处全修（safe＋unsafe fix＋手工 10 处），手工面 <30 阈值未退 correctness group。
- tsc：阶梯实测——strict:true 修复面 112 错/7 文件；退档 noImplicitAny:true＋strictNullChecks:true 仍 104 错/7 文件（syntax-check 41/batch-edit 24/req-gate 13/ocr-queue-gate 12/genfile-guard 8/silicon-guard 5/upgrade-sentinel 1），超与 biome 共用的 ≤150 行预算池（biome 已耗 48 行）→ **保持 strict:false**，存量 exclude 11 文件收编逐文件修后再升档。
- shfmt：整仓清欠完成——27 个 .sh 一次性 `shfmt -w -i 4`（install.sh/tests/*/formal-verify/review-loop），全仓 `shfmt -d -i 4` 零差已入 verify 门断言；新增 .sh 须 -i 4 落盘。syntax-check.md 旧账「任何 .sh 首编即报属预期」自此失效。
- 信任模型边界（两模型并存，不算推翻 PATH-only 判例）：①syntax-check 工程条件臂 PATH-only——防「任意用户仓内容经全局 hook 注入执行」（不可信内容面，hook 内被执程序仅走 PATH，禁 node_modules/.bin）；②ts-guard pre-commit——「本仓作者自有 node_modules＋显式 commit 动作」的本地开发门（可信自有仓面，bun run check 经 package.json scripts 跑自有工具；supply chain 责任在 lockfile 审计层）。
