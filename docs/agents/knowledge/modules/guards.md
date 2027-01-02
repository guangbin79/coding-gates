# 反射注册表（guards）

> 2026-12-29 自 ~/.dotfiles/docs/agents/knowledge/modules/ 迁入（组件规则随组件，真源本仓；文内指 dotfiles 的链接为历史引用）

> 反射（hook/机制强制）与规则（模型自觉）的分层契约：反射管下限（什么动作不允许发生），规则管常态（怎么少触发反射）；演化路径＝事故→立规（溯源门）→guard 反射化。新增/退役反射须同步本页，并与 `.agent/README.md` C 节部署条目成对维护（2026-12-10 盘点建页；盘点事故＝七 guard 手工建链未入部署清单、context-mode 退役无清算）。

## 活跃反射（插件面，~/.config/opencode/plugins/）

| 反射 | 规则源（知识模块/清单条目） | 模式 | 豁免 | 部署方式 |
|---|---|---|---|---|
| git-guard | worktree | hard 拦截 | GIT_GUARD_OFF | coding-gates install.sh |
| genfile-guard | Work 仓 AGENTS.md 生成物条目 | hard 拦截 | GENFILE_GUARD_OFF | coding-gates install.sh |
| req-gate-enforcer | req-discipline | hard 拦截 | REQ_GATE_OFF | coding-gates install.sh |
| agents-md-guard | AGENTS.md 读写元规则 | nudge | —（rc≠0 nudge） | coding-gates install.sh |
| silicon-guard | experience-memory | hard 拦截 | — | coding-gates install.sh |
| settle-auto | experience-memory | auto 代跑 | — | coding-gates install.sh |
| review-loop-trigger | review-loop | nudge | — | coding-gates install.sh |
| config-restart-nudge | .agent/README.md 生效纪律节 | nudge | — | coding-gates install.sh |
| agora 写闸/审批门（plugins/agora/） | agora 派发协议（skills agora-dispatch-gate/agora-ops） | hard 拦截 | 豁免面 B3（/tmp/opencode、非 git 仓、enforce off） | agents-agora（C 节逐字 cp 契约） |
| dispatch-gate-enforcer | agora-dispatch-gate skill＋harness-principles P1/P2 | hard 拦截（内错 fail-open） | DISPATCH_GATE_OFF＝1、只读 agent、marker 在场 | coding-gates install.sh |
| memory.ts（semantic-memory 注入） | experience-memory | 开工注入 | — | silicon-memory install.sh 后 cp（源仓契约，禁 symlink） |

## Harness 内建（非插件）

| 反射 | 说明 |
|---|---|
| 工具输出截断＋存盘 | opencode core：大输出替换为预览＋tool-output/ 存盘路径 |
| 权限系统＋ALLOW_COMMANDS | opencode.json permissions/mcp-shell 白名单（argv[0] 全路径精确匹配） |
| mcp-shell 服务端加固 | 拒 bash -c/find -exec/wrapper、重定向限 workdir、输出上限 1 MiB |

## 退役

| 反射 | 退役时点 | 备注 |
|---|---|---|
| context-mode 1.0.169 | V1→V2 迁移期 | 仅 V1 时代装载（本地 sentinel 补丁）；V2 配置/插件面零残留，知识页存档、维护契约作废 |

## 增补：dispatch-gate-enforcer 派发面仪式闸（2027-01-02）

- 拦截面：execute.before 平名 subagent／session.create／automation.create（subagent 已实证；后两平名未实证，debug 留痕观察探针 MISS 即无覆盖不报错）
- 仪式语义：仅校验 marker `~/.agents-agora-plaza/state/dispatch-gate/<sessionID>.md` 存在性（抛错型读，禁 existsSync——EACCES 静默 false＝fail-close 违背设计），不校验内容（req-gate 同信任模型）；不引入 agora B3 豁免（/tmp、非 git 仓照拦，比 agora 面严是设计本意）
- 豁免：只读 agent 集 {explore, vision}（文件头常量）；DISPATCH_GATE_OFF=1 服务级 kill switch；marker 在场
- 溯源：2027-01-02 用户裁定补派发面缺口（非 agora 面委托绕过三可定档），取代待事故反射化；派发前只读评审五处改单吸收
- 已知盲区（显式接受）：automation code action 运行时 send、shell/CLI 直跑无头会话不经本闸
- 实证补记（2027-01-02 spike 仪器＋无证 5/5 真机探针，撤销此前「结构性不可见」误判）：execute.before 对三非 agora 面均触发（真名 subagent／opencode_session_create／automation_create，后者子代理字段 input.action.to.subagent）；无证 5/5 实射通过（三派发面全 BLOCKED、只读 explore 与非子代理 automation 放行）；另附 marker 门控 spike 诊断仪（SPIKE marker 在场记录全量 event.tool 到 gate-spike.log，缺席零开销）。残盲区回归原始两项：automation code 运行时 send、shell/CLI 直跑无头会话。

## 增补：git-guard add 冲突标记咽喉闸（2026-12-10）

- 拦截面：bash 命令含 `git add` 时扫描目标文件，行首 `^<{7}( |$)` 或 `^>{7}( |$)` 即拦；仅 `^={7}$` 放行（setext/RST 防误伤）
- 目录锚优先级：命令文本 cd 前缀目标 > 会话 location（ag-276e7d 修复：真机探针实证会话锚在跨仓 cwd 下全部放行）
- 溯源：化石标记三度复发（INDEX 判例 20261113-122423-d596、issue#72 8d41）+ 20261210 经验库 rebase 三轮手工解
- 真机验收：五形态探针 4/5 绿（cd 拦/干净放/等号放/旧闸回归拦）；已知残缺陷＝GIT_GUARD_OFF=1 命令前缀 env 对插件不可见（服务级才生效，hint 文案修复单在途）
- 已知盲区（显式接受）：子 shell 内 cd、变量形态 cd——anchor-fallback 日志可观测

## 校准与溯源纪律

- 反射新增须带触发事故（规则须溯源门同样约束反射化）；阈值/豁免变更须记本页对应行
- 状态审计：`ls -la ~/.config/opencode/plugins/` 与本表逐行对账，孤儿/缺席即漂移信号

See also: plugin-deployment（历史引用，真源 ~/.dotfiles/docs/agents/knowledge/modules/plugin-deployment.md）
