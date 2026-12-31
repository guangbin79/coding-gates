# install.sh 变更纪律

## 教训
- 改 install.sh 任何提示输出（文案/形态/触发条件）须跑 `bash tests/install_sandbox.sh` 全量自测：§7 用 grep 断言提示内容，静态全量文案会撞「在位→静默」正向断言（2026-12-14 ag-29208f 实证：deps_hint 静态三行 `apt install python3` 令 `! grep -q 'python3'` 红）。
- 提示指引行按缺失过滤时勿用 `case`（命中首分支即跳出，多件缺失只出一行）；用独立 `[[ $missing == *x* ]] && echo` 链＋组尾 `true`（2026-12-14 实证：ocr 评审建议的 case 版本同中招，机械复现拦下）。
- 提示输出守纪律：内建 echo（勿引外部 cat——PATH 缺件 rc=127）＋ `|| true`（stderr 不可写如 `2>&-` 时保「恒 0 不拦截」契约）。
- 依赖探测勿用 `command -v`：它会静默跳过 PATH 中非可执行的同名占位、继续命中后方真件——假 binary 隔离（前置非可执行占位）随之失效，且「全工具在须静默」与「占位须提示」两断言同 PATH 下矛盾无解。用 probe 首命中裁决：逐目录扫描取首个含同名文件者，非可执行即缺失（2026-12-14 ag-44b9ba 实证：fakebin 臂真 shellcheck 可达致静默假绿）。
- 自动安装纪律：缺件安装仅经 `try_install`（sudo -n apt-get / pip3 --user，输出全吞、成败由复检裁定）；`GATES_AUTO_INSTALL=0` 为豁免开关——沙箱/验证门路径一律经它走纯提示分支，绝不触发真实 apt/pip。2026-12-31 扩展（ag-6b361ac2）：映射增 pipx（sudo apt-get）/bun（官方 curl 脚本免 sudo，装后 $HOME/.bun/bin 并入 PATH 供复检）/typescript-language-server（npm i -g，npm 缺失回退 sudo apt npm——apt-npm 全局前缀 root 属主、无 sudo npm i -g 恒 EACCES＝已知 fail-open 边界）；review-loop 增 ocr_install（npm 全局 CLI→插件文件缺失才 curl 上游 raw 落盘→~/.config/opencode npm install 插件依赖；npm/curl 缺失 return 1，npm 本体不自装）；fv 分支 crosshair 的 pipx 缺失先 try_install 代装再 pipx install。
- fv 分支代装（2026-12-25 ag-6b2e229d 实证）：esbmc 无 apt 映射不可复用 try_install，走自定义 `fv_install_esbmc`——pinned v8.9 release zip＋GitHub API 资产 digest 嵌入 `sha256sum -c` 校验（pinned URL 只钉版本不钉内容，产物落 PATH 被例行执行须钉内容）＋ `.install-ok` 完成标记（快路径凭 `[ -x ] && [ -f stamp ]`，中断残树无 stamp 重跑自动重装修复；stamp 用 `: > file` builtin 重定向，零新增外部依赖）＋ Linux guard（Linux ELF 装到他平台反噬 fail-open）＋ `$BIN/esbmc` 异源 fail-open 守卫（link() 同源纪律）。crosshair 走 pipx（2026-12-31 起 pipx 缺失先 try_install 代装再装）。fv 探测保 `command -v`（依据＝agora 派发单 ag-6b2e229d-83f929 goal 逐字「幂等：command -v 已在位→跳过」，契约文本在 plaza task page 非仓内可锚）与上条 probe 纪律刻意分叉；解钉后建议统一 probe——selftest §3 假件均 chmod +x，probe 兼容无技术障碍。
- hermetic stubbin 测试纪律（tests/formal-verify-install-selftest.sh 先例）：stubbin 面二分——安装器分支外部件逐件处置，**要放行的软链真身、要替换的写成 stub 脚本占位**（curl/unzip/pipx/sha256sum 系占位勿软链真身，否则离线自测触发真实下载）；软链清单再并上 **stub 脚本自身调用的工具**（实证两撞：stub 内 chmod 不在链→stub 非 0 退出→安装误报失败；后安装器用 touch 又撞一次，改 `: >` builtin 免链）。stub 记 marker 文件供断言调用次数（幂等断言＝标记数不增）。
- 代装 mark 断言臂须独立 hermetic 自测文件（tests/dep-install-selftest.sh，2026-12-31 ag-6b361ac2）：install_sandbox 顶部全局 `export GATES_AUTO_INSTALL=0` 铁律 C 钉死全路径——同文件里豁免断言与代装断言互斥不可共存，代装面扩展时照 fv-selftest 的 stubbin＋mark 模式另起文件。

## 验收口径
- `bash -n install.sh && shellcheck -x -S warning install.sh && bash tests/install_sandbox.sh` 三连绿为 install.sh 变更的最小门。
