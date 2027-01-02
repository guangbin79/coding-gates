#!/usr/bin/env bash
# install.sh — coding-gates 开发闸安装器（22 目标）：./install.sh req-gate | review-loop | goal-gate | recall-check | dispatch-gate | genfile-guard | git-guard | settle-auto | agents-md-guard | silicon-guard | syntax-check | ocr-queue-gate | ocr-queued | ocr-lint-rules | batch-edit | config-restart-nudge | wt-new | gy-worktree-strategy | formal-verify | ts-guard | policy-inject | sdd-plan-gate
# 各目标以 symlink 部署插件/命令/CLI/skill 进 ~/.config/opencode 与 ~/.local/bin；ocr-lint-rules 另部署评审规则进 ~/.opencodereview。
# 守卫纪律：目标已存在且 readlink -f 后不指向本仓 → 拒绝覆盖 exit 1；
# 指向本仓或不存在 → 幂等建链。
# review-loop 目标附加探测 OpenCodeReview 前置件（ocr CLI＋插件文件），缺失先 ocr_install 代装（三步照上游指引；GATES_AUTO_INSTALL=0 豁免恢复纯提示），复检仍缺 stderr 提示不拦截。
# syntax-check 目标附加探测 python3／shellcheck／shfmt／ruff（apt/pip3 映射）、bun（官方脚本免 sudo 代装，装后 $HOME/.bun/bin 并入 PATH）与 typescript-language-server（npm 代装，npm 缺失回退 apt npm＝EACCES fail-open 边界），缺失先 try_install 自动安装；
# （GATES_AUTO_INSTALL=0 豁免：跳过一切安装尝试恢复纯提示，沙箱/验证门专用），复检仍缺 stderr 提示不拦截。
# formal-verify 目标附加探测 esbmc/crosshair（缺失先代装：esbmc pinned v8.9 release zip 自定义安装进 ~/.local/opt＋软链、crosshair 走 pipx——pipx 缺失先 try_install 代装；GATES_AUTO_INSTALL=0 豁免同上），复检仍缺 stderr 提示不拦截。
# formal-verify 目标另部署 fw-mem.slice 切片总额闸（unit cp 落盘进 ~/.config/systemd/user＋systemctl --user daemon-reload＋--runtime set-property 即时生效——持久权威恒为 unit 文件；
# 异源 unit 在场跳过不覆盖；systemctl 缺失/用户 bus 不可用/GATES_AUTO_INSTALL=0 豁免——stderr 一行提示不拦截，formal-verify.sh 运行期 fail-open 直跑兜底）。
set -euo pipefail

usage() {
    echo "usage: ./install.sh req-gate | review-loop | goal-gate | recall-check | dispatch-gate | genfile-guard | git-guard | settle-auto | agents-md-guard | silicon-guard | syntax-check | ocr-queue-gate | ocr-queued | ocr-lint-rules | batch-edit | config-restart-nudge | wt-new | gy-worktree-strategy | formal-verify | ts-guard | policy-inject | sdd-plan-gate" >&2
    exit 1
}

[ $# -eq 1 ] || usage

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
PLUGINS="$HOME/.config/opencode/plugins"
COMMANDS="$HOME/.config/opencode/commands"
SKILLS="$HOME/.config/opencode/skills"
BIN="$HOME/.local/bin"

# link <链接落点> <仓内源>：守卫＋幂等建链
link() {
    local dest="$1" src="$2" cur
    mkdir -p "$(dirname "$dest")"
    if [ -e "$dest" ] || [ -L "$dest" ]; then
        cur="$(readlink -f "$dest" 2>/dev/null || true)" # 全断链（父目录亦缺）readlink rc=1：set -e 下空串落 reject 分支照常引导
        case "$cur" in
        "$REPO" | "$REPO"/*) ;;
        *)
            echo "拒绝覆盖：$dest（指向 $cur）。接管请确认后手工处理或删除后重跑" >&2
            exit 1
            ;;
        esac
    fi
    ln -sfn "$src" "$dest"
}

# ocr_hint：探测 OpenCodeReview 前置件（ocr CLI＋~/.config/opencode/plugins/open-code-review.ts），
# 缺失先 ocr_install 代装（GATES_AUTO_INSTALL=0 豁免），复检仍缺向 stderr 打缺失清单与安装指引；恒返回 0——不拦截（仅 review-loop 分支调用）。
ocr_plugin_present() { [ -e "$PLUGINS/open-code-review.ts" ] || [ -L "$PLUGINS/open-code-review.ts" ]; } # 三处共用判定（悬挂链接算在位）——防漂移
# ocr_install：OpenCodeReview 代装三步照上游指引——npm 全局装 CLI→插件文件缺失才 curl 上游 raw 落盘（在场/悬挂链一律不覆盖）→
# ~/.config/opencode 插件依赖 npm install；npm/curl 缺失 return 1（npm 本体不自装）；输出全吞，成败由 ocr_hint 复检裁定。
ocr_install() {
    if ! command -v npm >/dev/null 2>&1 || ! command -v curl >/dev/null 2>&1; then return 1; fi
    npm install -g @alibaba-group/open-code-review >/dev/null 2>&1 || true
    if ! ocr_plugin_present; then
        local tmp=""
        mkdir -p "$PLUGINS" 2>/dev/null || true
        # tmp 下载＋成功门控 mv：传输中断残片不落自动执行落点——ocr_plugin_present 判残文件在位＝永久静默中毒（R1-C①）
        if tmp="$(mktemp 2>/dev/null)" && curl -fsSL --connect-timeout 15 --speed-time 30 --speed-limit 10240 https://raw.githubusercontent.com/alibaba/open-code-review/main/plugins/open-code-review/opencode/open-code-review.ts -o "$tmp" 2>/dev/null; then
            mv -f "$tmp" "$PLUGINS/open-code-review.ts" 2>/dev/null || rm -f "$tmp" 2>/dev/null || true
        else
            rm -f "$tmp" 2>/dev/null || true # 失败清残：落点保持缺席→重跑重装（复检仍缺走提示兜底面不变）
        fi
    fi
    (cd "$HOME/.config/opencode" && npm install @opencode-ai/plugin @opencode/plugin@beta) >/dev/null 2>&1 || true
    return 0
}
ocr_hint() {
    local missing=""
    command -v ocr >/dev/null 2>&1 || missing="ocr CLI"
    ocr_plugin_present || missing="${missing:+$missing、}~/.config/opencode/plugins/open-code-review.ts"
    # 代装触发：有缺件，或 CLI＋插件文件在位但插件依赖目录缺（第三步复检盲区）——提示触发面保持 CLI＋文件两件不变（install_sandbox §6 断言锚，勿扩）
    if [ "${GATES_AUTO_INSTALL:-1}" != "0" ] && { [ -n "$missing" ] || { ocr_plugin_present && [ ! -d "$HOME/.config/opencode/node_modules/@opencode-ai/plugin" ]; }; }; then
        ocr_install || true
        command -v ocr >/dev/null 2>&1 && ocr_plugin_present && return 0 # 复检过＝静默
    fi
    [ -n "$missing" ] || return 0 # 盲区代装后两件在位而依赖目录仍缺：不进提示面（锚不扩）
    cat >&2 <<EOF
提示：未检测到 OpenCodeReview（缺失：$missing）——review-loop 评审矩阵的 ocr_review 快筛与「ocr 干净」豁免不可用（终闸不受影响）。安装（上游文档 https://github.com/alibaba/open-code-review/blob/main/plugins/open-code-review/opencode/README.md）：
  npm install -g @alibaba-group/open-code-review
  curl -fsSL https://raw.githubusercontent.com/alibaba/open-code-review/main/plugins/open-code-review/opencode/open-code-review.ts -o ~/.config/opencode/plugins/open-code-review.ts
  cd ~/.config/opencode && npm install @opencode-ai/plugin @opencode/plugin@beta
排队闸依赖 ocr_review 工具在位——缺任一件时 ocr-queue-gate 空转 no-op（终闸不受影响）。
EOF
    return 0
}

# compat_baseline：open-code-review/.compat 基线——ocr CLI／opencode／上游插件真身三元组
# （本机实测落盘，仅供部署后 drift 对照；只写不校验不拦截）。
compat_baseline() {
    local dir="$PLUGINS/open-code-review" ocr openc real
    ocr="$(command -v ocr 2>/dev/null || echo missing)"
    openc="$(command -v opencode 2>/dev/null || echo missing)"
    if ocr_plugin_present; then
        real="$(readlink -f "$PLUGINS/open-code-review.ts")"
    else
        real="missing"
    fi
    # 只写不校验不拦截：失败留一行 stderr 痕迹、不改安装器退出码（deps_hint 同款：提示可见、不拦截）
    if ! { mkdir -p "$dir" && printf 'ocr-cli=%s\nopencode=%s\nplugin-real=%s\n' "$ocr" "$openc" "$real" >"$dir/.compat"; } 2>/dev/null; then
        echo "提示：.compat 基线落盘失败（$dir 不可写？）——部署后 drift 对照不可用" >&2 || true
    fi
}

# ocr_version_hint：部署后采样 ocr version 打对照提示（仅提示不阻断；失败不拦截）。
ocr_version_hint() {
    if ! command -v ocr >/dev/null 2>&1; then
        echo "提示：ocr CLI 不在 PATH——ocr-queue-gate 将空转 no-op（ocr_review 工具不会注册），安装指引见 review-loop 分支提示" >&2
        return 0
    fi
    local v plugin=""
    v="$(ocr version 2>/dev/null | head -1 || true)"
    # CLI 在位但上游插件缺位：ocr_review 同样不会注册——共用判定补齐提示面
    ocr_plugin_present || plugin="——注意：上游 open-code-review.ts 缺位，ocr_review 工具不会注册，闸将空转 no-op（安装指引见 review-loop 分支提示）"
    echo "提示：ocr-queue-gate 部署完成——ocr version: ${v:-采样失败}${plugin}（排队闸依赖 ocr_review 工具在位；工具名消失＝闸自动 no-op）" >&2
}

# ocr_rules_hint：ocr-lint-rules 部署后提示（照 ocr_version_hint 形态：内建 echo、仅提示不阻断；stderr 写失败被 || true 吞掉不改退出码——deps_hint 同款守卫）。
ocr_rules_hint() {
    if ! command -v ocr >/dev/null 2>&1; then
        echo "提示：ocr CLI 不在 PATH——评审规则已部署但暂不生效，装 ocr 后自动生效" >&2 || true
        return 0
    fi
    echo "提示：ocr-lint-rules 部署完成——评审规则经 ~/.opencodereview/rule.json 全局层生效（编辑 $REPO/ocr-lint-rules/rule.json 即时生效，无需重装）；单文件验证：ocr rules check <文件>" >&2 || true
}

# probe <tool>：PATH 首个命中须可执行才算在——command -v 会静默跳过非可执行占位（假 binary 隔离失效），
# 故逐目录扫描：首个含同名文件的目录即裁决（显式 return，缺失判定不靠 rc 继承——B册终闸 F2）。
probe() {
    local d
    local -a dirs
    IFS=: read -ra dirs <<<"$PATH"
    for d in "${dirs[@]}"; do
        if [ -f "$d/$1" ]; then
            [ -x "$d/$1" ] && return 0
            return 1
        fi
    done
    return 1
}

# try_install <tool>：缺依赖按映射尝试自动安装（输出全吞，成败由调用方复检裁定）；恒不拦截。
# 仅 Linux；apt-get 用绝对路径——sudo 无 secure_path 的系统上裸名按调用者 PATH 解析，可被劫持到 root 执行位（C册终闸 F1）；
# sudo -n 免交互，无 sudo/无缓存即失败；ruff 走 pip3 --user 免 sudo，无 pip3 fallback 装 python3-pip；
# pipx 走 sudo apt-get；bun 走官方 curl 脚本免 sudo（装后 $HOME/.bun/bin 并入 PATH）；typescript-language-server 走 npm i -g，npm 缺失回退 sudo apt npm。
try_install() {
    [ "$(uname -s)" = "Linux" ] || return 1
    case "$1" in
    python3) sudo -n /usr/bin/apt-get install -y python3 >/dev/null 2>&1 ;;
    shellcheck) sudo -n /usr/bin/apt-get install -y shellcheck >/dev/null 2>&1 ;;
    shfmt) sudo -n /usr/bin/apt-get install -y shfmt >/dev/null 2>&1 ;;
    ruff)
        if command -v pip3 >/dev/null 2>&1; then
            pip3 install --user ruff >/dev/null 2>&1
        else
            sudo -n /usr/bin/apt-get install -y python3-pip >/dev/null 2>&1 && pip3 install --user ruff >/dev/null 2>&1
        fi
        ;;
    pipx) sudo -n /usr/bin/apt-get install -y pipx >/dev/null 2>&1 ;;
    bun)
        curl -fsSL https://bun.sh/install 2>/dev/null | bash >/dev/null 2>&1 # 官方脚本免 sudo
        [ -d "$HOME/.bun/bin" ] && export PATH="$HOME/.bun/bin:$PATH"        # 装后并入 PATH 供复检 probe 命中
        ;;
    typescript-language-server)
        if command -v npm >/dev/null 2>&1; then
            npm install -g typescript typescript-language-server >/dev/null 2>&1
        else
            # apt-npm 全局前缀 root 属主：无 sudo npm i -g 恒 EACCES＝已知 fail-open 边界（复检仍缺走提示兜底）
            sudo -n /usr/bin/apt-get install -y npm >/dev/null 2>&1 && npm install -g typescript typescript-language-server >/dev/null 2>&1
        fi
        ;;
    *) return 1 ;;
    esac
}

# deps_hint：探测 syntax-check 运行时依赖（python3 .py 语法执行器、shellcheck .sh lint、ruff .py lint、shfmt .sh 格式臂、
# bun .ts 语法裁决器、typescript-language-server TS 语言服务——均有 try_install 映射），
# 缺失先 try_install（GATES_AUTO_INSTALL=0 豁免跳过一切安装尝试），复检仍缺/不可行者打原提示兜底；
# 恒返回 0——不拦截部署（仅 syntax-check 分支调用）。
deps_hint() {
    local missing="" remain="" t
    probe python3 || missing="python3"
    probe shellcheck || missing="${missing:+$missing }shellcheck"
    probe shfmt || missing="${missing:+$missing }shfmt"
    probe ruff || missing="${missing:+$missing }ruff"
    probe bun || missing="${missing:+$missing }bun"
    probe typescript-language-server || missing="${missing:+$missing }typescript-language-server"
    [ -n "$missing" ] || return 0
    if [ "${GATES_AUTO_INSTALL:-1}" != "0" ]; then
        # shellcheck disable=SC2086 # 缺失清单空格分词逐项安装
        for t in $missing; do try_install "$t" || true; done
    fi
    # shellcheck disable=SC2086
    for t in $missing; do probe "$t" || remain="${remain:+$remain、}$t"; done
    [ -n "$remain" ] || return 0
    # 提示尽力而为：stderr 不可写（如 2>&-）时吞掉写失败，不改安装器退出码
    {
        echo "提示：未检测到 syntax-check 运行时依赖（缺失：$remain）——对应检查层将静默跳过，其余层不受影响。建议安装："
        [[ "$remain" == *python3* ]] && echo "  apt install python3      # .py 语法检查执行器"
        [[ "$remain" == *shellcheck* ]] && echo "  apt install shellcheck   # .sh lint 层"
        [[ "$remain" == *shfmt* ]] && echo "  apt install shfmt        # .sh 格式臂"
        [[ "$remain" == *ruff* ]] && echo "  pip install ruff         # .py lint 层"
        [[ "$remain" == *bun* ]] && echo "  curl -fsSL https://bun.sh/install | bash  # .ts 语法层裁决器"
        [[ "$remain" == *typescript-language-server* ]] && echo "  npm install -g typescript typescript-language-server  # TS 语言服务"
        true
    } >&2 || true
    return 0
}

# fv_install_esbmc：esbmc 代装（无 apt 映射不可复用 try_install）——pinned v8.9 release zip：curl 下载→unzip
# 进 ~/.local/opt/esbmc-v8.9→软链 ~/.local/bin；已解压跳过下载只补软链；失败 stderr 一行提示不拦截（恒 return 0）。
fv_install_esbmc() {
    local opt="$HOME/.local/opt/esbmc-v8.9" tmp=""
    [ "$(uname -s)" = "Linux" ] || {
        echo "提示：esbmc 代装仅 Linux（当前 $(uname -s)）——跳过，对应臂运行时 SKIP 不拦截" >&2 || true; return 0
    } # Linux ELF：他平台装了也是死二进制反噬 fail-open
    if [ -e "$BIN/esbmc" ] && [ "$(readlink -f "$BIN/esbmc" 2>/dev/null)" != "$opt/release/bin/esbmc" ]; then
        echo "提示：$BIN/esbmc 异源已存在——跳过软链不覆盖（link() 同源纪律，fail-open 不拦截）" >&2 || true; return 0
    fi
    mkdir -p "$opt" "$BIN" 2>/dev/null || true # 兜底建目录：失败由后续链落失败提示
    if [ -x "$opt/release/bin/esbmc" ] && [ -f "$opt/.install-ok" ]; then
        ln -sf "$opt/release/bin/esbmc" "$BIN/esbmc" 2>/dev/null || true; return 0
    fi # 幂等重跑：解压完成（stamp）才只补软链——中断残树无 stamp 走重装修复
    if command -v curl >/dev/null 2>&1 && command -v unzip >/dev/null 2>&1 && tmp="$(mktemp -d 2>/dev/null)" &&
        curl -fsSL --connect-timeout 15 --speed-time 30 --speed-limit 10240 https://github.com/esbmc/esbmc/releases/download/v8.9/esbmc-linux.zip -o "$tmp/esbmc-linux.zip" &&
        printf '%s  %s\n' "883c96da91183c53225a1b8d063e9351f8e7049c6add30d2eb6dbfe13add90c3" "$tmp/esbmc-linux.zip" | sha256sum -c --status - &&
        unzip -qo "$tmp/esbmc-linux.zip" -d "$opt" &&
        [ -x "$opt/release/bin/esbmc" ] && ln -sf "$opt/release/bin/esbmc" "$BIN/esbmc" 2>/dev/null && : >"$opt/.install-ok" 2>/dev/null; then
        :
    else
        echo "提示：esbmc 代装失败（缺 curl/sha256sum/unzip 或下载/校验/解压）——对应臂运行时 SKIP 不拦截；手工见 ESBMC GitHub release v8.9 esbmc-linux.zip（解压后 ln -sf release/bin/esbmc 进 ~/.local/bin）" >&2 || true
    fi
    [ -z "$tmp" ] || rm -rf "$tmp" 2>/dev/null || true # mktemp 临时目录用后清理：失败不拦截
    return 0
}

# fv_hint：探测 formal-verify 运行时依赖（esbmc C/C++ 臂、crosshair Python 臂），缺失先代装
# （GATES_AUTO_INSTALL=0 豁免——deps_hint 同款；esbmc 走 fv_install_esbmc，crosshair 走 pipx、pipx 缺失先 try_install 代装），
# 复检仍缺 stderr 一行提示；恒返回 0——不拦截（仅 formal-verify 分支调用；缺工具对应臂运行时 SKIP fail-open）。
fv_hint() {
    local missing="" remain="" t px=""
    command -v esbmc >/dev/null 2>&1 || missing="esbmc"
    command -v crosshair >/dev/null 2>&1 || missing="${missing:+$missing }crosshair"
    [ -n "$missing" ] || return 0
    if [ "${GATES_AUTO_INSTALL:-1}" != "0" ]; then
        # shellcheck disable=SC2086 # 缺失清单空格分词逐项代装（deps_hint 同款）
        for t in $missing; do
            case "$t" in
            esbmc) fv_install_esbmc ;;
            crosshair)
                command -v pipx >/dev/null 2>&1 || try_install pipx || true # pipx 缺失先 apt 代装（输出全吞）
                pipx install crosshair-tool >/dev/null 2>&1 || true ;;      # 输出全吞：成败由复检裁定（try_install 同款）
            esac
        done
    fi
    # shellcheck disable=SC2086
    for t in $missing; do command -v "$t" >/dev/null 2>&1 || [ -x "$BIN/$t" ] || remain="${remain:+$remain、}$t"; done # -x $BIN：代装落点不在 PATH 不误报缺失
    [ -n "$remain" ] || return 0
    # 提示尽力而为：stderr 不可写（如 2>&-）时吞掉写失败，不改安装器退出码（deps_hint 同款守卫）
    case "$remain" in *crosshair*) command -v pipx >/dev/null 2>&1 || px="（pipx 仍缺——apt install pipx 后 pipx install crosshair-tool）" ;; esac
    echo "提示：formal-verify 缺失运行时工具（$remain）$px——对应臂运行时 SKIP 不拦截；esbmc 见 ESBMC GitHub release v8.9 esbmc-linux.zip（解压后 ln -sf release/bin/esbmc 进 ~/.local/bin），crosshair 用 pipx install crosshair-tool" >&2 || true
    return 0
}

# fw_slice_deploy：fw-mem.slice 切片总额闸部署（三层内存治理第 2 层：单进程 prlimit 4G→切片总额 ⅔×MemTotal 自适应（GATES_FV_SLICE_MB 可覆盖）→整机）——
# unit **cp 落盘**（非 link()：机器配置须自洽于 worktree 清理——链回本 env 的软链被 janitor 扫走即悬空＝切片闸静默退化 prlimit 单层；
# 同 marker 守卫：落点已在场且非本工具落盘内容→跳过不覆盖，异源 unit 保全）＋daemon-reload 加载＋--runtime set-property 即时生效（值取自 unit 文件，运行期 drop-in 随会话终结自清）；
# 机器配置步 fail-open：systemctl 缺失/bus 不可用/set-property 失败只 stderr 一行提示不拦截（formal-verify.sh 探测 slice 缺位自动拆前缀直跑）；
# GATES_AUTO_INSTALL=0 豁免跳过（沙箱/验证门同 deps_hint 纪律）；回滚＝rm unit＋systemctl --user daemon-reload（--runtime drop-in 随会话终结自清；需立即清加 systemctl --user revert fw-mem.slice）。
fw_slice_deploy() {
    local d="$HOME/.config/systemd/user"
    if [ "${GATES_AUTO_INSTALL:-1}" = "0" ]; then
        echo "提示：GATES_AUTO_INSTALL=0——跳过 fw-mem.slice 部署（沙箱/验证门豁免；机器配置步不进验证面）" >&2 || true
        return 0
    fi
    if ! command -v systemctl >/dev/null 2>&1; then
        echo "提示：systemctl 缺失——fw-mem.slice 切片闸未部署（运行期 fail-open 仅 prlimit 单层；systemd 机器重跑 ./install.sh formal-verify 补上）" >&2 || true
        return 0
    fi
    if { [ -e "$d/fw-mem.slice" ] || [ -L "$d/fw-mem.slice" ]; } && ! { [ -f "$d/fw-mem.slice" ] && grep -q "formal-verify 求解器切片总额闸" "$d/fw-mem.slice" 2>/dev/null; }; then
        echo "提示：$d/fw-mem.slice 已在场且非本工具落盘——跳过不覆盖（异源 unit 保全；确认后删除再重跑）" >&2 || true
        return 0
    fi
    mkdir -p -- "$d" 2>/dev/null || true # 行内理由：fail-open——目录建失败由下方 cp 落盘失败提示兜底呈现（fv_install_esbmc 兜底建目录同款）
    cp -f "$REPO/formal-verify/fw-mem.slice" "$d/fw-mem.slice" 2>/dev/null || {
        echo "提示：unit 落盘失败（源 $REPO/formal-verify/fw-mem.slice 缺失或 $d 不可写）——切片闸未部署，运行期 fail-open 直跑" >&2 || true; return 0
    }                   # 行内理由：stderr 压制防刷屏，真实根因（源 unit 缺失／落点不可写）由本提示穷举呈现
    local sm mt bytes=0 # sm=旋钮值单位 MB；mt=MemTotal 单位 kB；bytes＝写 unit 的字节数（汇合点，两臂各按源单位换算勿混乘）
    sm="${GATES_FV_SLICE_MB:-}"
    case "$sm" in *[!0-9]*) sm='' ;; esac                       # 纯数字校验：非纯数字落空→自动推导
    [ -n "$sm" ] && [ ${#sm} -lt 13 ] && sm=$((10#$sm)) || sm=0 # 10# 十进制归一剥前导零＋<13 位封顶防 MB×2^20 溢出 int64（家法先例 formal-verify 内存闸/bin/ocr-queued）
    if [ "$sm" -ge 1 ]; then                                    # 旋钮纯数字→MB 覆盖直接采用
        bytes=$((sm * 1024 * 1024))
    else # 自动推导：⅔×MemTotal，bytes=kB×1024——MemTotal 单位 kB 非 MB，错乘 1048576 得 TiB 级＝切片静默无闸（R1 blocker，ap-819116d42d5cb343 拒审）；缺失/畸形→bytes=0 留源 unit 20G 缺省＝fail-open
        mt="$(sed -n 's/^MemTotal:[[:space:]]*\([0-9][0-9]*\) kB.*/\1/p' /proc/meminfo 2>/dev/null | head -n1)"
        case "$mt" in '' | *[!0-9]*) mt=0 ;; esac
        [ ${#mt} -lt 13 ] || mt=0                   # 位数封顶同旋钮：畸形巨值防 $(( )) 溢出
        [ "$mt" -ge 1 ] && bytes=$((mt * 2048 / 3)) # ⅔×MemTotal×1024＝mt×2048/3（SC2017：除法收尾无 a/b*c 形；mt 已 <13 位封顶，×2048 无溢出，整数除法更精确）
    fi
    if [ "$bytes" -ge 1 ]; then sed -i "s/^MemoryMax=.*/MemoryMax=$bytes/" "$d/fw-mem.slice" 2>/dev/null || true; fi # 字节值写进落盘 unit＝持久权威；下方 --runtime set-property 段从 unit 提取（单一权威）自然跟随勿另行硬编码（if 形替代 A&&B||C——SC2015）
    if ! systemctl --user daemon-reload >/dev/null 2>&1; then
        echo "提示：systemctl --user daemon-reload 失败（用户 bus 不可用？）——unit 已落盘未加载，运行期 fail-open 直跑（登录会话内重跑 ./install.sh formal-verify 生效）" >&2 || true
        return 0
    fi
    systemctl --user revert fw-mem.slice >/dev/null 2>&1 || true # 清前版部署遗留的持久 control drop-in（set-property 无 --runtime 时代产物）；revert 连带清除运维自置 drop-in——异源守卫只护 unit 文件，自置 drop-in 重装即被清（unit 文件恢复权威，防硬编码常量锁死生效限额）
    local mm msm
    mm="$(sed -n 's/^MemoryMax=//p' "$d/fw-mem.slice" | head -n1)"
    msm="$(sed -n 's/^MemorySwapMax=//p' "$d/fw-mem.slice" | head -n1)"
    if [ -n "$mm" ] && [ -n "$msm" ] && systemctl --user set-property --runtime fw-mem.slice "MemoryMax=$mm" "MemorySwapMax=$msm" >/dev/null 2>&1; then # 值取自刚落盘 unit＝单一权威（--runtime 只活本用户会话，会话内改 unit 重跑安装即生效、无常量钉死）
        echo "提示：fw-mem.slice 部署完成（MemoryMax=$mm MemorySwapMax=$msm 切片总额闸，--runtime 即时生效会话终回落 unit 文件值；验证 systemctl --user show fw-mem.slice -p MemoryMax；回滚 rm $d/fw-mem.slice＋systemctl --user daemon-reload）" >&2 || true
    else
        echo "提示：set-property --runtime 失败或 unit 值缺失——unit 已加载，新激活 scope 仍按 unit 文件值受限（运行中 slice 即时生效需重跑）" >&2 || true
    fi
    return 0
}

case "$1" in
req-gate)
    link "$PLUGINS/req-gate-enforcer.ts" "$REPO/req-gate/req-gate-enforcer.ts"
    link "$COMMANDS/req-gate.md" "$REPO/req-gate/command.md"
    link "$BIN/req-check" "$REPO/req-gate/req-check"
    ;;
review-loop)
    # hooks 不部署：插件启动自检 ensureHooks 幂等自动配 core.hooksPath
    link "$PLUGINS/review-loop-trigger.ts" "$REPO/review-loop/review-loop-trigger.ts"
    link "$COMMANDS/review-loop.md" "$REPO/review-loop/command/review-loop.md"
    ocr_hint
    ;;
goal-gate)
    link "$SKILLS/goal-gate" "$REPO/goal-gate/opencode"
    ;;
recall-check)
    link "$SKILLS/recall-check" "$REPO/recall-check/opencode"
    ;;
dispatch-gate)
    link "$PLUGINS/dispatch-gate-enforcer.ts" "$REPO/dispatch-gate/dispatch-gate-enforcer.ts"
    ;;
genfile-guard)
    link "$PLUGINS/genfile-guard.ts" "$REPO/genfile-guard/genfile-guard.ts"
    ;;
git-guard)
    link "$PLUGINS/git-guard.ts" "$REPO/git-guard/adapters/opencode/git-guard.ts"
    ;;
settle-auto)
    link "$PLUGINS/settle-auto.ts" "$REPO/settle-auto/settle-auto.ts"
    ;;
agents-md-guard)
    link "$PLUGINS/agents-md-guard.ts" "$REPO/agents-md-guard/agents-md-guard.ts"
    link "$BIN/agents-md-lint" "$REPO/agents-md-guard/agents-md-lint" # 闸运行时依赖：AGENTS_MD_LINT_CMD 默认命令（2026-12-28 自 dotfiles bin/ 迁入，工具依赖统一本仓部署）
    link "$BIN/sdd-lint" "$REPO/sdd-lint/sdd-lint.sh"                 # 计划文档 Dispatch 字段校验闸 CLI（纯工具无插件面，随本部署面同落）
    link "$BIN/sdd-brief" "$REPO/sdd-brief/sdd-brief.sh"              # 计划文档派发简表 CLI（消费同源 Dispatch 字段，随本部署面同落）
    ;;
silicon-guard)
    link "$PLUGINS/silicon-guard.ts" "$REPO/silicon-guard/silicon-guard.ts"
    ;;
syntax-check)
    link "$PLUGINS/syntax-check.ts" "$REPO/syntax-check/syntax-check.ts"
    deps_hint
    ;;
ocr-queue-gate)
    # 部署名 zz- 前缀钉尾：opencode 按 plugins 文件名字典序串行执行各插件的 tool.transform
    # （2.6.3 沙箱实测：每轮重建重放、跨插件 get 可见），本闸须排上游 open-code-review.ts
    # 之后才能 get("ocr_review") 命中——裸名 ocr-queue-gate 字典序反在上游之前（c<p）必 MISS。
    link "$PLUGINS/zz-ocr-queue-gate.ts" "$REPO/ocr-queue-gate/ocr-queue-gate.ts"
    compat_baseline
    ocr_version_hint
    ;;
ocr-queued)
    link "$BIN/ocr-queued" "$REPO/bin/ocr-queued.sh" # ocr 排队启动器：CLI 直发评审走 review.lock 串行＋心跳（formal-verify 同款源带 .sh 链出裸名惯例）
    ;;
ocr-lint-rules)
    link "$HOME/.opencodereview/rule.json" "$REPO/ocr-lint-rules/rule.json"
    ocr_rules_hint
    ;;
batch-edit)
    link "$PLUGINS/batch-edit.ts" "$REPO/batch-edit/batch-edit.ts"
    ;;
config-restart-nudge)
    link "$PLUGINS/config-restart-nudge.ts" "$REPO/config-restart-nudge/config-restart-nudge.ts"
    ;;
wt-new)
    link "$BIN/wt-new" "$REPO/bin/wt-new" # worktree 铸名器（req-check 同款 ~/.local/bin CLI 惯例）
    ;;
gy-worktree-strategy)
    link "$PLUGINS/gy-worktree-strategy.ts" "$REPO/gy-worktree-strategy/gy-worktree-strategy.ts" # worktree strategy 插件（T3）
    ;;
formal-verify)
    # fw_slice_deploy 先于链接：异源 gate 链接在场时（gate 属主仓/env 交叉安装常态）link() 拒绝 exit 1——
    # 机器配置步（slice 部署）若排链后永远够不到；部署物先落、链接守卫照旧拒绝不掩盖
    fw_slice_deploy
    link "$SKILLS/formal-verify" "$REPO/formal-verify/opencode"
    link "$BIN/formal-verify" "$REPO/formal-verify/opencode/formal-verify.sh"
    fv_hint
    ;;
ts-guard)
    # 部署面只落 coding-gates 自身：pre-commit 进 core.hooksPath 目录链（已设如 review-loop
    # ensureHooks 自配的 review-loop/hooks 时进其目录共存，不动 post-commit stamping），
    # 未设＝缺省 .git/hooks（容忍后被 hooksPath claim 遮蔽）。link() 守卫拒绝覆盖异源 pre-commit。
    # GATES_TS_GUARD_REPO 指沙箱仓（install_sandbox 专用；缺省 $REPO）。
    hooksrepo="${GATES_TS_GUARD_REPO:-$REPO}"
    hooksdir="$(git -C "$hooksrepo" rev-parse --git-path hooks 2>/dev/null || true)" # 行内理由：非 git 仓（含 git 本体缺失 rc127／dubious ownership rc128）同落空串走下方 fail-open 分支只提示不拦截——部署面无 git 环境不因安装器退出非零
    if [ -z "$hooksdir" ]; then
        echo "提示：$hooksrepo 非 git 仓——ts-guard pre-commit 未部署" >&2 || true
    else
        case "$hooksdir" in /*) ;; *) hooksdir="$hooksrepo/$hooksdir" ;; esac # rev-parse 相对输出按 toplevel 归一（与 git 相对 hooksPath 语义一致）
        mkdir -p "$hooksdir"
        link "$hooksdir/pre-commit" "$REPO/ts-guard/pre-commit"
        [ -x "$hooksdir/pre-commit" ] || echo "提示：$REPO/ts-guard/pre-commit 缺可执行位——git find_hook 按缺席静默跳过，闸无声 no-op（chmod +x 源文件后重跑）" >&2 || true # 行内理由：link 只建链，生效执行位随仓内源文件，显式探测防静默 no-op（probe() 拒非可执行占位同款纪律）；|| true 保 hint 不改退出码
        echo "提示：ts-guard pre-commit 已部署（$hooksdir/pre-commit → 本仓组件；缺件 fail-open，bun run check 失败阻塞 commit）" >&2 || true                        # 行内理由：stderr 写失败（2>&-）不改安装器退出码（deps_hint 同款守卫）
    fi
    ;;
policy-inject)
    # 插件链 $PLUGINS 根；policy.md 链 $PLUGINS/policy-inject/（部署面同名稳定策略位，link() 守卫
    # 纪律同款：异源拒绝覆盖）。运行时插件读仓内 realpath 兄弟 policy.md（读时读证——编辑仓文件
    # 免重装即时生效，ocr-lint-rules 同款纪律）；kill switch POLICY_INJECT_OFF=1。
    link "$PLUGINS/policy-inject.ts" "$REPO/policy-inject/policy-inject.ts"
    link "$PLUGINS/policy-inject/policy.md" "$REPO/policy-inject/policy.md"
    ;;
sdd-plan-gate)
    link "$PLUGINS/sdd-plan-gate.ts" "$REPO/sdd-plan-gate/sdd-plan-gate.ts"
    link "$COMMANDS/sdd-lint.md" "$REPO/sdd-lint/command.md" # 命令面同目标落 commands
    ;;
*) usage ;;
esac
