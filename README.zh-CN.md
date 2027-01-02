# coding-gates

[![made for opencode v2](https://img.shields.io/badge/made%20for-opencode%20v2-6e7bff.svg)](https://opencode.ai)

[English](README.md) | [简体中文](README.zh-CN.md)

> 一句话：面向 [opencode](https://opencode.ai) v2 的机械纪律闸族产品仓——进门先写验收标准（req-gate）、目标派发先过三查（goal-gate）、出门先过评审环（review-loop），写后再自查代码召回与语法，外加按需形式化验证。

## 快速开始

前置：[opencode](https://opencode.ai) v2、`bash`、`git`。可选依赖缺失先按映射代装再复检（apt/pip3/npm/pipx/curl；bun 走官方脚本、会向 shell rc 追加 PATH；`GATES_AUTO_INSTALL=0` 豁免恢复纯提示），复检仍缺只 stderr 提示不拦截：不装 [OpenCodeReview](https://github.com/alibaba/open-code-review/blob/main/plugins/open-code-review/opencode/README.md) 则 review-loop 终闸照常、仅 ocr 快筛与「ocr 干净」豁免不可用；缺 `python3`/`bun` 则 syntax-check 对应层静默跳过。

```bash
git clone https://github.com/guangbin79/coding-gates.git
cd coding-gates
./install.sh req-gate      # 部署 3 个 symlink
./install.sh review-loop   # 部署 2 个 symlink
./install.sh goal-gate     # 部署 1 个 symlink
./install.sh recall-check  # 部署 1 个 symlink
./install.sh syntax-check  # 部署 1 个 symlink
./install.sh ocr-lint-rules  # 部署 1 个 symlink（ocr 全局评审规则）
./install.sh formal-verify  # 部署 2 个 symlink（skill＋formal-verify CLI）
./install.sh ts-guard       # 部署 pre-commit 钩子进本仓（bun run check 门）
./install.sh policy-inject  # 部署 2 个 symlink（会话启动策略插件＋策略正文）
```

`./install.sh` 无参/错参打印全部 20 目标 usage 并退出非零——上面仅列主打闸。部署只建 symlink、幂等可重跑；落点已有异源文件绝不覆盖（打印「拒绝覆盖：<目标>（指向 <现状>）」并退出 1，接管是人工确认步骤）。装完重启 opencode（或重载插件）生效。

> **Super Agent 三支柱**：本仓是「纪律」支柱；另两根：[agents-agora](https://github.com/guangbin79/agents-agora)（「编排」）· [silicon-memory](https://github.com/guangbin79/silicon-memory)（「记忆」）——记忆指导决策、纪律产出验收、编排串全程。

![Super Agent 三支柱架构](docs/img/super-agent-pillars.png)

## 组件

**req-gate——进门闸。** `execute.before` 插件：会话首个产品 edit/write 被阻断，直到需求门记录落盘——先于代码写下的验收标准，三选一：`PASS(trivial)`（≤1 文件 ≤20 行）、`PASS`（可执行验收清单）或 `ESCALATE`；`PASS` 全式收口前另有一轮零共享批评步挑战清单与方案（critical 必修）。配套：`req-check` CLI 与 `/req-gate` 命令。

**review-loop——出门评审环。** 完成插件：上次评审后又动了产品代码，下次空闲即注入提示驱动 `/review-loop`（判定→评审→修复→绿门禁→复审→上报）；启动时仅在未设置时自配 `core.hooksPath`。锚契约见 [docs/components.md](docs/components.md)。

**goal-gate——目标资格审查门。** 作用于派发链之前：三查——可达成（现场勘察环境，禁凭记忆）、可验证（验收口径机械可判）、两层收口（目标→子目标→叶子三层树）；超限复杂度回给目标来源方，不越权深拆。判据真源：`goal-gate/module/goal-gate.md`。

**sdd-lint——计划文档 Dispatch 字段校验闸。** bash CLI（零外部依赖）：校验 writing-plans 产出计划文档（`### Task N:` 块）的机器可读 **Dispatch:** 行——R1 块内必有 Dispatch 行；R2 四字段齐备（id/depends-on/accept/parallel-safe）；R3 id 与任务号一致；R4 depends-on 仅向后引用且 id 存在（none 合法，结构无环）；R5 accept 非空（含反引号命令）；R6 parallel-safe 仅 yes|no。无参缺省扫 `docs/superpowers/plans/*.md`，违规逐条报（文件:行号＋规则号＋原因），有违规退出 1。

**sdd-brief——计划文档派发简表 CLI。** bash＋awk（零外部依赖）：读 writing-plans 计划文档，抽取各任务 **Dispatch:** 字段出对齐简表（id/depends-on/title/parallel/accept），拓扑序（被依赖者在前），依赖引用输入中不存在 id 的行标 `⚠ 未满足`；`--tsv` 直通中间 TSV。供拆层→确认门一览派发粒度。

**sdd-plan-gate——计划文档写时校验闸。** `execute.before` 插件：edit/write/batch_edit 落点在 `docs/superpowers/plans/*.md` 时按新内容 materialize 终态临时文件调 `sdd-lint`，违规拦截写入并回 findings 原文（`SDD_PLAN_GATE_OFF=1` 豁免）；`/sdd-lint` 命令是同一 linter 的按需手跑入口。

**recall-check——写后代码召回自查。** 写查同部件：经验捕获带代码指纹（写），逻辑单元完成后以摘要＋标识符查语义记忆防再踩坑（查）。

**syntax-check——写盘语法闸。** `execute.after` 插件：写/改受检文件后自动跑对应层语法裁决器（10s 超时），失败摘要追加进工具输出当场喂回模型；通过即静默。裁决器缺失该层静默跳过——有映射先代装（`GATES_AUTO_INSTALL=0` 豁免），复检仍缺只 stderr 提示不拦截。

| 层 | 扩展名 | 裁决器 | 依赖缺失 |
|---|---|---|---|
| shell | `.sh` | `bash -n`＋`shellcheck -x -S warning`＋`shfmt -d -i 4`（格式） | 该层静默跳过 |
| python | `.py` | `python3` `ast.parse`（utf-8-sig）＋`ruff` | 该层静默跳过 |
| JS（ESM/CJS） | `.mjs`/`.cjs` | `node --check` | 该层静默跳过 |
| TypeScript | `.ts`/`.mts`/`.cts` | `bun build --no-bundle`（语法层）＋工程条件臂：`tsc --noEmit -p`／`biome check` 仅当被编文件 realpath 向上找到最近 `tsconfig.json`/`biome.json` 且对应二进制在 `PATH` 上才出鞘——任一缺失静默跳过 | 该层静默跳过 |
| C | `.c` | `cc`→`gcc`→`clang`＋`-fsyntax-only` | 该层静默跳过 |
| C++ | `.cpp`/`.cc`/`.cxx` | `c++`→`g++`→`clang++`＋`-fsyntax-only` | 该层静默跳过 |

**formal-verify——按需形式化验证。** 按扩展名路由：`.c`/`.cpp`/`.cc`/`.cxx` 跑 ESBMC，`.py` 跑 ESBMC Python 前端＋CrossHair 契约检查双臂（任一真反例即 FAIL），bash/TS 显式 SKIP；工具缺失 fail-open 跳过并提示安装。C 入口语义：以具体实参调 `main` 只验证该条路径——把参数以未初始化局部变量传入才验证全部输入。判定顺序、SKIP 分类与契约写法见 [docs/components.md](docs/components.md)。

**ocr-lint-rules——ocr 全局评审规则。** 把 `ocr-lint-rules/rule.json` 以 symlink 部署到 `~/.opencodereview/rule.json`——[OpenCodeReview](https://github.com/alibaba/open-code-review/blob/main/plugins/open-code-review/opencode/README.md) `ocr` CLI 的评审规则全局层——编辑仓内文件即时生效、无需重装；**ocr-queue-gate——OCR 串行队列。** 包裹上游 `ocr_review` 工具，并发评审串行排队、不打满共享本地端点，并以心跳标记示活——长排队不会像会话挂死。

## 部署落点

| 闸 | symlink | 仓内源 |
|---|---|---|
| req-gate | `~/.config/opencode/plugins/req-gate-enforcer.ts` | `req-gate/req-gate-enforcer.ts` |
| req-gate | `~/.config/opencode/commands/req-gate.md` | `req-gate/command.md` |
| req-gate | `~/.local/bin/req-check` | `req-gate/req-check` |
| review-loop | `~/.config/opencode/plugins/review-loop-trigger.ts` | `review-loop/review-loop-trigger.ts` |
| review-loop | `~/.config/opencode/commands/review-loop.md` | `review-loop/command/review-loop.md` |
| goal-gate | `~/.config/opencode/skills/goal-gate` | `goal-gate/opencode` |
| recall-check | `~/.config/opencode/skills/recall-check` | `recall-check/opencode` |
| syntax-check | `~/.config/opencode/plugins/syntax-check.ts` | `syntax-check/syntax-check.ts` |
| ocr-queue-gate | `~/.config/opencode/plugins/zz-ocr-queue-gate.ts` | `ocr-queue-gate/ocr-queue-gate.ts` |
| ocr-lint-rules | `~/.opencodereview/rule.json` | `ocr-lint-rules/rule.json` |
| batch-edit | `~/.config/opencode/plugins/batch-edit.ts` | `batch-edit/batch-edit.ts` |
| config-restart-nudge | `~/.config/opencode/plugins/config-restart-nudge.ts` | `config-restart-nudge/config-restart-nudge.ts` |
| policy-inject | `~/.config/opencode/plugins/policy-inject.ts` | `policy-inject/policy-inject.ts` |
| policy-inject | `~/.config/opencode/plugins/policy-inject/policy.md` | `policy-inject/policy.md` |

## 验收

```bash
bash -n install.sh && bash tests/install_sandbox.sh   # 安装器沙箱：一次性 HOME 断言 39 项（symlink 落回本仓/重跑幂等/异源拒覆盖/依赖仅提示；python3/bun/ocr 缺席部分条件跳过）
bun install && bun run check                          # 本仓工程门：tsc --noEmit ＋ biome check .
```

live e2e 是操作者步骤：部署并重启 opencode 后跑 `review-loop/e2e/review-loop-e2e.sh`（需 tmux＋真实 opencode serve）。

## 配置

| 环境变量 | 缺省 | 说明 |
|-----|---------|-------------|
| `REQ_GATE_OFF` | 关 | `=1` 使 req-gate 完全惰性（卸装＝删 symlink） |
| `REQ_GATE_DEBUG` | 关 | `=1` 把闸门判定追加到 req-gate 调试日志 |
| `REVIEW_LOOP_OFF` | 关 | `=1` 使 review-loop 完全惰性 |
| `REVIEW_LOOP_DEBUG` | 关 | `=1` 每次闸门评估落 `.review-loop/` 日志 |
| `REVIEW_LOOP_IDLE_MIN_S` | `10` | 完成后空闲多少秒才跑闸门（e2e/演练旋钮） |
| `REVIEW_LOOP_COOLDOWN_S` | `600` | 两次注入间 marker 冷却窗（e2e/演练旋钮） |
| `OCR_QUEUE_HEARTBEAT_MS` | `30000` | ocr 队列闸心跳 touch 间隔（e2e/演练旋钮） |
| `OCR_QUEUE_DEBUG` | 关 | `=1` 把队列闸判定追加到 `<cwd>/.review-loop/.ocr-queue-gate.log` |

## 安全模型

- **只 symlink 不拷贝**——插件保持 builtin-only imports（`node:*` 经运行时解析）；拷进插件目录改 bare import 会静默挂死。禁止把 symlink 换成拷贝。
- **拒绝覆盖守卫**——部署落点上的异源文件绝不替换；接管是人工确认步骤。
- **豁免开关**——`REQ_GATE_OFF=1` / `REVIEW_LOOP_OFF=1` 不动文件即可让插件惰性。
- **状态不出仓**——req-gate 记录落 `TMPDIR`；`.review-loop/` 为机器本地态，已 gitignore。

上述行为的闸体机制：[docs/components.md](docs/components.md)。

## FAQ

**怎么更新？**

```bash
git pull --ff-only      # 部署就是指向本仓的 symlink——pull 即生效
./install.sh <目标>     # 安装器只刷新链接（幂等）
```

**怎么卸载？** 删掉上表所列 symlink（可选：对 `core.hooksPath` 指向本仓的仓执行 `git config --unset core.hooksPath`，并删 `.review-loop/` 标记）。或设两个 `*_OFF` 开关软禁用。

**还依赖 dotfiles 吗？** 不依赖。2026-11-08 提取后工件根在本仓内自定位；`~/.dotfiles` 回退仅为旧 dotfiles 布局保留。

**平台？** Linux（已验证，即开发环境）。macOS 理论可用（只需 bash＋coreutils＋node）但未实测。

## 文档

- [docs/components.md](docs/components.md) — 各组件内部机制（英文页：批评步协议、review-loop 锚契约、goal-gate 三层树、语法闸降噪门、ocr 规则层级、队列加锁）
- [review-loop/module/review-loop.md](review-loop/module/review-loop.md) — review-loop 判据真源
- [goal-gate/module/goal-gate.md](goal-gate/module/goal-gate.md) — goal-gate 判据真源
- [recall-check/module/recall-check.md](recall-check/module/recall-check.md) — recall-check 判据真源

## 许可

本仓提取自 [guangbin79/dotfiles](https://github.com/guangbin79/dotfiles)，暂未附带独立 LICENSE 文件。
