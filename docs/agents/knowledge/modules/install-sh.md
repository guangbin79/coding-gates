# install.sh 变更纪律

## 教训
- 改 install.sh 任何提示输出（文案/形态/触发条件）须跑 `bash tests/install_sandbox.sh` 全量自测：§7 用 grep 断言提示内容，静态全量文案会撞「在位→静默」正向断言（2026-12-14 ag-29208f 实证：deps_hint 静态三行 `apt install python3` 令 `! grep -q 'python3'` 红）。
- 提示指引行按缺失过滤时勿用 `case`（命中首分支即跳出，多件缺失只出一行）；用独立 `[[ $missing == *x* ]] && echo` 链＋组尾 `true`（2026-12-14 实证：ocr 评审建议的 case 版本同中招，机械复现拦下）。
- 提示输出守纪律：内建 echo（勿引外部 cat——PATH 缺件 rc=127）＋ `|| true`（stderr 不可写如 `2>&-` 时保「恒 0 不拦截」契约）。
- 依赖探测勿用 `command -v`：它会静默跳过 PATH 中非可执行的同名占位、继续命中后方真件——假 binary 隔离（前置非可执行占位）随之失效，且「全工具在须静默」与「占位须提示」两断言同 PATH 下矛盾无解。用 probe 首命中裁决：逐目录扫描取首个含同名文件者，非可执行即缺失（2026-12-14 ag-44b9ba 实证：fakebin 臂真 shellcheck 可达致静默假绿）。
- 自动安装纪律：缺件安装仅经 `try_install`（sudo -n apt-get / pip3 --user，输出全吞、成败由复检裁定）；`GATES_AUTO_INSTALL=0` 为豁免开关——沙箱/验证门路径一律经它走纯提示分支，绝不触发真实 apt/pip。

## 验收口径
- `bash -n install.sh && shellcheck -x -S warning install.sh && bash tests/install_sandbox.sh` 三连绿为 install.sh 变更的最小门。
