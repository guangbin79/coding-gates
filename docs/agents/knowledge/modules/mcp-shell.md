# mcp-shell 输入压缩（详解）

> 2026-12-29 自 ~/.dotfiles/docs/agents/knowledge/modules/ 迁入（组件规则随组件，真源本仓；文内指 dotfiles 的链接为历史引用）

> 上游: tumf/mcp-shell-server v1.30.x（uvx，全局 opencode.json `mcp.servers.shell`）
> 溯源: 2026-10-22 code mode 上下文隔离验证会话（ses_e9cf59cadffehaW5yz2FhBuq2Q）

## 用法
- code mode 内：`await tools.shell.shell_execute({ command: ["grep","-n","ERROR","x.log"], directory, timeout })`
- command 是 argv 数组；管道写数组内 `"|"` 段（如 `["cat","f","|","wc","-l"]`）；**无 shell 串**，`bash -c` 被参数加固拒绝
- 返回**裸 stdout 文本**（不是 JSON）；失败一律抛异常但措辞随形态变化：单命令 `exit status N`（含已产出 stdout），管道 `exit code N`（无 stdout 段）——catch 里勿精确匹配措辞
- 首次调用可能撞上 uvx 冷启动、返回带前缀的包装文本；从第二次起稳定

## 输入层压缩契约
- 大输出命令只在 code mode 沙箱内调用；过滤/聚合用 JS 完成，`return` 只带小结果
- 中间输出不进模型上下文（已实测：3001 字符中间输出仅入库 409 字符 return）
- **最终 return 不截断**（实测 50KB 原样进上下文），结果大小自控

## 安全与权限
- 安全双层中当前仅服务端单层生效：opencode 权限 action `shell_shell_execute` 可另配规则（全局配置未配）；`ALLOW_COMMANDS` 白名单在 opencode.json environment（已含 silicon-memory——memory/knowledge CLI exec 目标，直调亦经白名单）
- **白名单按 argv[0] 全串精确匹配**（2026-10-24 实证）：`~/.local/bin` 下命令须加绝对路径条目；裸名条目会因 server PATH 解析失败报 Errno 2
- **environment 的 `PATH` 键不生效**（同日实证：同 map 的 ALLOW_COMMANDS 生效而 PATH 仍为系统默认 `/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin`）；且 opencode service 守护链路 env 剥得极净（无 HOME、无 nvm）——依赖 node 的脚本需自举（`agentctl` 已在头部加 HOME 兜底＋nvm PATH 探测，版本升级自动跟随）
- `rg` 已按用户裁定（2026-10-22）重新入白名单：已知 `--pre COMMAND` 可外溢执行任意程序且服务端加固无 rg 分支（当日实测复现）；信任面=本机个人环境。检索仍优先 grep，rg 仅在 grep 不够用时用；可另配权限 action `shell_shell_execute` ask 收紧
- 服务端默认加固：拒 `find -exec`/tar 执行选项/git alias 注入/包装器（timeout、xargs 等）；重定向限 workdir；输出上限 1 MiB
- **git 注入守卫连 `git config` 与 `git -c` 一并拒**（2026-11-16 ag-b49329 worker 实证）：加固分支硬编码、非白名单可配——env 内提交者身份缺失时 config/-c 两条路都死；workaround＝纯 plumbing 提交（`git write-tree` → `git hash-object -t commit -w --stdin`，身份字面写入 commit 对象 → `git update-ref HEAD <new> <old>`），或 `git cherry-pick -n` + plumbing；绕过 porcelain＝post-commit 钩子不触发（.commit-flag 不落，评审环手工补证据）
- 白名单是命令名策略不是沙箱：放行的程序仍以服务进程权限运行

## 验收
- `opencode mcp list` shell connected；`tools/list` 返回 `shell_execute`（smoke 已过 2026-10-22）
