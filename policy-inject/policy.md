# 全局软策略（policy-inject 每会话注入一次；读时读证，编辑免重装）

## req-gate 需求纪律
- 接需求先两判：不清晰→提问（req-gate 快检）；复杂（派发仍占主会话 70% 上下文）→建议 plan 固定计划、每阶段新会话
- 需求先测试后代码：测试带 `Req: <id>`，源仓 docs/reqs/scratch.md 记行（无 docs/reqs/ 则不适用）；只替代不改写（新 id＋旧条目 dropped/parked）；commit 带 `Req:` trailer
- 合并前双绿：全量测试通过＋req-check 退出码 0；性质形需求三判据全中（核心纯函数/全称性质/函数稳定）才可声明形式化验收→formal-verify
- 详细: docs/agents/knowledge/modules/req-discipline.md

## review-loop 开发完成自动评审
- 开发完成自动评审：按评审循环矩阵修复至绿（≤3 轮）；超限上报
- 详细: docs/agents/knowledge/modules/review-loop.md（设计哲学同目录 review-loop-philosophy.md）

## worktree 铁律
- 除 Trivial（≤1 文件≤20 行）外所有修改先进 worktree：../${REPO}__wt-${TYPE}-${BRIEF}__${MMDDHHMM}[-4位随机]，路径禁斜杠
- 线性历史：merge 仅 --ff-only/--squash；pull 仅 --rebase/-r 或 --ff-only；清理/守卫/豁免细则见详解页
- 详细: docs/agents/knowledge/modules/worktree.md

## 推送预授权（git-guard 系合并纪律）
- 门内合并致本地 main 领先即推 origin：纯 ff，禁 force，非 ff 停手问；非主支不并主

## mcp-shell 输入压缩
- 输出大或需聚合 → code mode 调 tools.shell.shell_execute，JS 过滤只 return 小结果，中间输出不进上下文；短命令看原始输出 → 原生 shell
- 返回裸 stdout；非零退出/拒绝抛异常（catch 取 status）；return 不截断，自控大小
- 详细: docs/agents/knowledge/modules/mcp-shell.md

## 检索策略
- 检索策略：结构化代码检索/约束验证优先 AST 级工具，纯文本检索用文本工具；改写后必须运行测试；工具真源与欠账台账见本仓 docs/agents/knowledge/modules/toolchain.md
