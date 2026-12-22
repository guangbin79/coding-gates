# coding-gates

[![made for opencode v2](https://img.shields.io/badge/made%20for-opencode%20v2-6e7bff.svg)](https://opencode.ai)

[English](README.md) | [简体中文](README.zh-CN.md)

三道开发质量闸＋一项写后自查的独立产品仓，面向 [opencode](https://opencode.ai) v2——**req-gate**（进门闸）＋**goal-gate**（目标资格审查门）＋**review-loop**（出门评审环）＋**recall-check**（写后代码召回自查）。提取自 [guangbin79/dotfiles](https://github.com/guangbin79/dotfiles)：插件以 symlink 部署、保持 builtin-only imports（仅 `node:*`），随仓附带配套命令、钩子、CLI 与测试。

> **Super Agent 三支柱**：本仓为「纪律」支柱（req-gate 进门闸＋goal-gate 目标资格审查＋review-loop 出门评审环＋recall-check/syntax-check 写后闸）。另两根：[opencode-agora](https://github.com/guangbin79/opencode-agora)（「编排」，调度 Router）· [silicon-memory](https://github.com/guangbin79/silicon-memory)（「记忆」，存算分离）。记忆指导决策、纪律产出验收、编排串全程——三仓协同构成 super agent 实现。

![Super Agent 三支柱架构](docs/img/super-agent-pillars.png)

## 快速开始

前置：[opencode](https://opencode.ai) v2、`bash`、`git`。review-loop 评审矩阵选配 [OpenCodeReview](https://github.com/alibaba/open-code-review/blob/main/plugins/open-code-review/opencode/README.md)——不装则终闸零共享评审照常，ocr 快筛与「ocr 干净」豁免不可用；`./install.sh review-loop` 探测到缺失件时 stderr 提示安装方法（不拦不代装）。syntax-check 另探测 `python3` 与 `bun`（可选）：缺失仅 stderr 一行提示（不拦不代装），对应层静默跳过——其余层不受影响。

```bash
git clone https://github.com/guangbin79/coding-gates.git
cd coding-gates
./install.sh req-gate      # 部署 3 个 symlink
./install.sh review-loop   # 部署 2 个 symlink
./install.sh goal-gate     # 部署 1 个 symlink
./install.sh recall-check  # 部署 1 个 symlink
./install.sh syntax-check  # 部署 1 个 symlink
./install.sh ocr-lint-rules  # 部署 1 个 symlink（ocr 全局评审规则）
```

无参/错参打印 usage 退出非零。守卫纪律：目标已存在且 `readlink -f` 后不指向本仓时，打印「拒绝覆盖：<目标>（指向 <现状>）。接管请确认后手工处理或删除后重跑」并退出 1——绝不覆盖你已有的工具；指向本仓或不存在的目标则幂等建链。装完重启 opencode（或重载插件）生效。

## 组件

**req-gate——进门闸。** `execute.before` 插件：阻断会话首个产品 edit/write，直到需求门记录落在 `<TMPDIR||/tmp>/opencode/req-gate/<sessionID>.md`（仓外落盘，不脏 worktree）。记录即先于代码写下的验收标准，三选一：`PASS(trivial)`（≤1 文件 ≤20 行）、`PASS`（可执行验收清单）或 `ESCALATE`。`PASS` 全式收口前含零共享批评步（2026-11-21）：先拟 2–3 行方案段，经语义召回相似事故线索后由批评子代理挑战清单与方案（恰好一轮，critical 必修），结论落 `CRITIC: PASS/REVISED/SKIPPED` 行。配套：`req-check` CLI（用 `docs/reqs/scratch.md` 条目交叉核对代码里的 `Req:` 标签）与 `/req-gate` 命令。

**review-loop——出门评审环。** 完成插件：会话在上次评审后又动了产品代码，下次空闲即注入提示驱动 agent 跑 `/review-loop`——判定→评审→修复→绿门禁→复审→上报。启动时 `ensureHooks` 幂等配置 `core.hooksPath`（仅在未设置时），不部署钩子也有 post-commit 盖章。配套：post-commit/post-checkout/pre-push 钩子、`/review-loop` 命令、知识模块（`review-loop/module/review-loop.md`）与 e2e 套件。`.review-loop/.last-reviewed` 锚与 `.review-base` 评审链根（同轮维护——链根证明评审范围自任务起点起覆盖全量交付）共同构成开放评审契约——[opencode-agora](https://github.com/guangbin79/opencode-agora) 在 `done` 时校验、合并前复检的就是这两件。

**goal-gate——目标资格审查门。** 作用于派发链之前：指挥会话收到要派发/委托的目标、或收到 issue 类未经对话塑形的外部目标时，先过三查——可达成（现场勘察环境包络定夺，禁凭记忆下判）、可验证（验收口径机械可判）、两层收口（目标→子目标→叶子任务三层树内收口，第 3 层以下是执行者解空间）。结构＝判据真源＋薄绑定：`goal-gate/module/goal-gate.md` 为 harness 无关的真源（绑定层引用、禁复制正文），`goal-gate/opencode/SKILL.md` 做本环境槽位绑定；issue-agent 经 PROTOCOL 引用判据真源。超限复杂度回给目标来源方（在场提问，或异步起草澄清/拆分供确认），不越权深拆。

**recall-check——写后代码召回自查。** 写查同部件：经验捕获带代码指纹（写）、逻辑单元完成后以摘要+标识符查语义记忆防再踩（查）；判据真源 recall-check/module，opencode 绑定随 install.sh 部署。

**syntax-check——写盘语法闸。** `execute.after` 插件：agent 写/改受检文件后自动跑对应层语法裁决器（10s 超时），失败摘要追加进工具输出当场喂回模型。通过即静默（零 context 噪音）；裁决器缺失时对应层静默跳过——安装器仅 stderr 提示，绝不代装。

| 层 | 扩展名 | 裁决器 | 依赖缺失 |
|---|---|---|---|
| shell | `.sh` | `bash -n`＋`shellcheck -x -S warning` | 该层静默跳过 |
| python | `.py` | `python3` `ast.parse`（utf-8-sig）＋`ruff` | 该层静默跳过 |
| JS（ESM/CJS） | `.mjs`/`.cjs` | `node --check` | 该层静默跳过 |
| TypeScript | `.ts`/`.mts`/`.cts` | `bun build --no-bundle` | 该层静默跳过（无 tsc 臂） |
| C | `.c` | `cc`→`gcc`→`clang`＋`-fsyntax-only` | 该层静默跳过 |
| C++ | `.cpp`/`.cc`/`.cxx` | `c++`→`g++`→`clang++`＋`-fsyntax-only` | 该层静默跳过 |

C/C++ 降噪：仅含 `error:` 的行参与裁定；裁定行全部命中缺文件指纹（`No such file or directory`／`file not found`／`no input files`）即静默跳过，任一其余 `error:` 行照常 FAIL——宽松指纹兼吞写后即删竞态。三条边界：`.h`/`.hpp` 不裁决（头文件无独立编译上下文）；host 编译器默认 `-std` 即上限——C++17+ 特性在老 g++ 机器可能假 FAIL，本闸刻意不钉 `-std`；`bun build --no-bundle` 不解析 import，缺模块零误报。`node --check` 刻意只管 JS（对合法 TypeScript 一律拒绝）。

**ocr-lint-rules——ocr 全局评审规则。** 把 `ocr-lint-rules/rule.json` 以 symlink 部署到 `~/.opencodereview/rule.json`——[OpenCodeReview](https://github.com/alibaba/open-code-review/blob/main/plugins/open-code-review/opencode/README.md) `ocr` CLI 的评审规则全局层——编辑仓内文件即时生效、无需重装（持续补充机制）。规则发现层级：custom `--rule` > 项目 `.opencodereview/rule.json` > 全局 `~/.opencodereview/rule.json` > 系统内置；每条规则把 doublestar glob（`**`、`{a,b}` 花括号）映射到一条评审指南，`merge_system_rule: true` 与命中的系统规则叠加而非替换（种子全部 `true`，保留系统内置的正确性/安全/性能维度）。种子规则只覆盖代码路径（`.sh`/`.bash`、`.py`、`.ts`/`.mts`/`.cts`），聚焦可机查 lint 纪律；验证命令 `ocr rules check <文件>`，自检入口 `bash tests/ocr-lint-rules-selftest.sh`。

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
| ocr-lint-rules | `~/.opencodereview/rule.json` | `ocr-lint-rules/rule.json` |
| batch-edit | `~/.config/opencode/plugins/batch-edit.ts` | `batch-edit/batch-edit.ts` |
| config-restart-nudge | `~/.config/opencode/plugins/config-restart-nudge.ts` | `config-restart-nudge/config-restart-nudge.ts` |

hooks 不部署：review-loop 插件自配 `core.hooksPath` 指向其工件根——2026-11-08 提取后工件根就在本仓内解析（`review-loop/hooks`，与插件同级）。遗留的 `review-loop/install.sh`（enroll/unenroll/audit 辅助器）如今同样从本仓取源。

## 验收

```bash
bash -n install.sh && bash tests/install_sandbox.sh
```

沙箱测试在一次性 `HOME`（mktemp）下跑安装器，断言 32 项：各目标部署的 symlink 均落回本仓、重跑幂等、预置异源目标被拒绝且退出 1、python3/bun 依赖探测缺时仅提示、部署的 ocr 评审规则在沙箱 `HOME` 下可解析（其中四项在 `python3`/`bun`/`ocr` 本体缺席时条件跳过）。live e2e 是操作者步骤：部署并重启 opencode service 后跑 `review-loop/e2e/review-loop-e2e.sh`（需 tmux＋真实 opencode serve）。

## 配置

| 环境变量 | 缺省 | 说明 |
|-----|---------|-------------|
| `REQ_GATE_OFF` | 关 | `=1` 使 req-gate 完全惰性（卸载＝删 symlink） |
| `REQ_GATE_DEBUG` | 关 | `=1` 把闸门判定追加到 req-gate 调试日志 |
| `REVIEW_LOOP_OFF` | 关 | `=1` 使 review-loop 完全惰性 |
| `REVIEW_LOOP_DEBUG` | 关 | `=1` 每次闸门评估落 `.review-loop/` 日志 |
| `REVIEW_LOOP_IDLE_MIN_S` | `10` | 完成后空闲多少秒才跑闸门（e2e/演练旋钮） |
| `REVIEW_LOOP_COOLDOWN_S` | `600` | 两次注入间 marker 冷却窗（e2e/演练旋钮） |

## 安全模型

- **只 symlink 不拷贝**——插件保持 builtin-only imports（`node:*` 经运行时解析）；拷进插件目录改 bare import 会静默挂死。禁止把 symlink 换成拷贝。
- **拒绝覆盖守卫**——部署落点上的异源文件绝不替换；接管是人工确认步骤。
- **豁免开关**——`REQ_GATE_OFF=1` / `REVIEW_LOOP_OFF=1` 不动文件即可让插件惰性。
- **状态不出仓**——req-gate 记录落 `TMPDIR`；`.review-loop/` 为机器本地态，已 gitignore。

## FAQ

**怎么更新？** `git pull` 后重跑 `./install.sh <目标>`——部署就是指向本仓的 symlink，pull 即生效；安装器只刷新链接（幂等）。

**怎么卸载？** 删掉上表九个 symlink（可选：对 `core.hooksPath` 指向本仓的仓执行 `git config --unset core.hooksPath`，并删 `.review-loop/` 标记）。或设两个 `*_OFF` 开关软禁用。

**还依赖 dotfiles 吗？** 不依赖。2026-11-08 提取后工件根在本仓内自定位；`~/.dotfiles` 回退仅为旧 dotfiles 布局保留。

**平台？** Linux（已验证，即开发环境）。macOS 理论可用（只需 bash＋coreutils＋node）但未实测。
