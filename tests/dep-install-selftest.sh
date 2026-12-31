#!/usr/bin/env bash
# dep-install-selftest.sh — install.sh 代装面离线自测（2026-12-31 扩展面）：bun／typescript-language-server／
# ocr 三步／pipx（fv crosshair 臂）代装＋GATES_AUTO_INSTALL=0 豁免零尝试。HOME=mktemp＋PATH 全 hermetic
# （只含 stubbin，真 curl/npm/sudo 一概不可达）；stub 以 mark 文件断言调用次数（formal-verify-install-selftest 同款模式）。
# 独立文件理由：install_sandbox 顶部全局 export GATES_AUTO_INSTALL=0（铁律 C）钉死全路径，代装臂不可入内。
set -u
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
passed=0 failed=0
pass() { passed=$((passed + 1)); }
fail() {
    failed=$((failed + 1))
    echo "FAIL: $*"
}
SBX="$(mktemp -d)" SBX2="$(mktemp -d)" SBX3="$(mktemp -d)" SBX4="$(mktemp -d)" SBX5="$(mktemp -d)" SBX6="$(mktemp -d)"
trap 'rm -rf "$SBX" "$SBX2" "$SBX3" "$SBX4" "$SBX5" "$SBX6"' EXIT

# mk_stubbin <沙箱> <marks> <臂>：stubbin 面按臂裁剪（真身软链只放安装器分支所需外部件；stub 脚本自身
# 调用的工具一并软链入列——cat/chmod，fv-selftest 两撞实证）。臂关键词：curl/npm/sudo/esbmc。
mk_stubbin() {
    local s="$1" m="$2" arms="$3" t
    mkdir -p "$s/stubbin" "$m"
    for t in bash cat chmod dirname mkdir readlink ln rm mktemp uname; do ln -s "$(command -v "$t")" "$s/stubbin/$t"; done
    if [[ "$arms" == *curl* ]]; then # bun 臂仿真官方脚本落假 bun 进 $HOME/.bun/bin；ocr 臂落插件文件
        cat >"$s/stubbin/curl" <<EOF
#!/usr/bin/env bash
echo curl >> "$m/curl"
case "\$*" in
*bun.sh*) mkdir -p "\$HOME/.bun/bin"; printf '#!/usr/bin/env bash\n' > "\$HOME/.bun/bin/bun"; chmod +x "\$HOME/.bun/bin/bun" ;;
*open-code-review.ts*) mkdir -p "\$HOME/.config/opencode/plugins"; printf 'export const p=1\n' > "\$HOME/.config/opencode/plugins/open-code-review.ts" ;;
esac
EOF
        chmod +x "$s/stubbin/curl"
    fi
    if [[ "$arms" == *npm* ]]; then # CLI 装臂与插件依赖装臂共用：落假 ocr／tsserver 进 stubbin（幂等），每次调用 mark +1
        cat >"$s/stubbin/npm" <<EOF
#!/usr/bin/env bash
echo npm >> "$m/npm"
printf '#!/usr/bin/env bash\n' > "$s/stubbin/ocr"
printf '#!/usr/bin/env bash\n' > "$s/stubbin/typescript-language-server"
chmod +x "$s/stubbin/ocr" "$s/stubbin/typescript-language-server"
EOF
        chmod +x "$s/stubbin/npm"
    fi
    if [[ "$arms" == *sudo* ]]; then # 仿真 apt：落假 pipx 进 stubbin（PATH 首位→后续 pipx 命中即此假件）
        cat >"$s/stubbin/sudo" <<EOF
#!/usr/bin/env bash
echo sudo >> "$m/sudo"
cat > "$s/stubbin/pipx" <<'PX'
#!/usr/bin/env bash
echo pipx >> "$m/pipx"
printf '#!/usr/bin/env bash\n' > "\$HOME/.local/bin/crosshair"
chmod +x "\$HOME/.local/bin/crosshair"
PX
chmod +x "$s/stubbin/pipx"
EOF
        chmod +x "$s/stubbin/sudo"
    fi
    if [[ "$arms" == *esbmc* ]]; then # fv esbmc 臂沿用 fv-selftest 的 unzip/sha256sum 仿真
        cat >"$s/stubbin/unzip" <<EOF
#!/usr/bin/env bash
echo unzip >> "$m/unzip"
mkdir -p "$s/.local/opt/esbmc-v8.9/release/bin"
printf '#!/usr/bin/env bash\n' > "$s/.local/opt/esbmc-v8.9/release/bin/esbmc"
chmod +x "$s/.local/opt/esbmc-v8.9/release/bin/esbmc"
EOF
        chmod +x "$s/stubbin/unzip"
        cat >"$s/stubbin/sha256sum" <<EOF
#!/usr/bin/env bash
echo sha256sum >> "$m/sha256sum"
exit 0
EOF
        chmod +x "$s/stubbin/sha256sum"
    fi
}

# ---- ① bun 臂：stub curl 仿真官方脚本落假 bun 进 $HOME/.bun/bin → 复检命中即静默（输出不含 bun 字样）----
mk_stubbin "$SBX" "$SBX/marks" "curl"
out="$(PATH="$SBX/stubbin" HOME="$SBX" bash "$REPO/install.sh" syntax-check 2>&1)"
rc=$?
if [ "$rc" -eq 0 ] && [ "$(wc -l <"$SBX/marks/curl")" -eq 1 ] && [ -x "$SBX/.bun/bin/bun" ] &&
    ! printf '%s\n' "$out" | grep -q 'bun'; then pass; else fail "bun 代装 curl 恰1+复检静默 (rc=$rc)"; fi

# ---- ② tsserver 臂：stub npm 落假 typescript-language-server 进 stubbin → 复检命中即静默 ----
mk_stubbin "$SBX2" "$SBX2/marks" "npm"
out="$(PATH="$SBX2/stubbin" HOME="$SBX2" bash "$REPO/install.sh" syntax-check 2>&1)"
rc=$?
if [ "$rc" -eq 0 ] && [ "$(wc -l <"$SBX2/marks/npm")" -eq 1 ] && [ -x "$SBX2/stubbin/typescript-language-server" ] &&
    ! printf '%s\n' "$out" | grep -q 'typescript-language-server'; then pass; else fail "tsserver 代装 npm 恰1+复检静默 (rc=$rc)"; fi

# ---- ③ ocr 全装臂：无 CLI 无插件 → npm 恰 2（CLI＋插件依赖两步）＋curl 恰 1（插件文件）→ 静默 ----
mk_stubbin "$SBX3" "$SBX3/marks" "curl npm"
out="$(PATH="$SBX3/stubbin" HOME="$SBX3" bash "$REPO/install.sh" review-loop 2>&1)"
rc=$?
if [ "$rc" -eq 0 ] && [ "$(wc -l <"$SBX3/marks/npm")" -eq 2 ] && [ "$(wc -l <"$SBX3/marks/curl")" -eq 1 ] &&
    [ -e "$SBX3/.config/opencode/plugins/open-code-review.ts" ] &&
    ! printf '%s\n' "$out" | grep -q 'OpenCodeReview'; then pass; else fail "ocr 全装 npm恰2+curl恰1+静默 (rc=$rc)"; fi

# ---- ④ ocr 盲区臂：假 ocr＋插件文件预置、node_modules/@opencode-ai/plugin 缺 → 代装触发；
# 插件文件在场不覆盖（curl stub 在列但零调用＝mark 文件不存在即实证）＋静默 ----
mk_stubbin "$SBX4" "$SBX4/marks" "curl npm"
printf '#!/usr/bin/env bash\n' >"$SBX4/stubbin/ocr"
chmod +x "$SBX4/stubbin/ocr"
mkdir -p "$SBX4/.config/opencode/plugins"
printf 'export const p=1\n' >"$SBX4/.config/opencode/plugins/open-code-review.ts"
out="$(PATH="$SBX4/stubbin" HOME="$SBX4" bash "$REPO/install.sh" review-loop 2>&1)"
rc=$?
if [ "$rc" -eq 0 ] && [ "$(wc -l <"$SBX4/marks/npm")" -eq 2 ] && [ ! -e "$SBX4/marks/curl" ] &&
    [ "$(cat "$SBX4/.config/opencode/plugins/open-code-review.ts")" = "export const p=1" ] &&
    ! printf '%s\n' "$out" | grep -q 'OpenCodeReview'; then pass; else fail "ocr 盲区 npm恰2+在场不覆盖+静默 (rc=$rc)"; fi

# ---- ⑤ GATES_AUTO_INSTALL=0 豁免臂：review-loop＋syntax-check 零安装尝试（marks 全空）＋缺失提示照常 ----
mk_stubbin "$SBX5" "$SBX5/marks" ""
out="$(PATH="$SBX5/stubbin" GATES_AUTO_INSTALL=0 HOME="$SBX5" bash "$REPO/install.sh" review-loop 2>&1)"
rc=$?
out2="$(PATH="$SBX5/stubbin" GATES_AUTO_INSTALL=0 HOME="$SBX5" bash "$REPO/install.sh" syntax-check 2>&1)"
rc2=$?
if [ "$rc" -eq 0 ] && [ "$rc2" -eq 0 ] && [ -z "$(ls "$SBX5/marks")" ] &&
    printf '%s\n' "$out" | grep -q 'OpenCodeReview' && printf '%s\n' "$out2" | grep -q 'bun'; then pass; else fail "豁免零尝试+缺失提示照常 (rc=$rc rc2=$rc2)"; fi

# ---- ⑥ pipx 臂（formal-verify 目标）：stub sudo 仿真 apt 落 pipx 进 stubbin（sudo mark 恰1）→
# stub pipx 落 crosshair 进 .local/bin（pipx mark 恰1）；esbmc 臂沿用 fv-selftest 的 unzip 仿真 ----
mk_stubbin "$SBX6" "$SBX6/marks" "curl sudo esbmc"
mkdir -p "$SBX6/.local/bin"
out="$(PATH="$SBX6/stubbin:$SBX6/.local/bin" HOME="$SBX6" bash "$REPO/install.sh" formal-verify 2>&1)"
rc=$?
if [ "$rc" -eq 0 ] && [ "$(wc -l <"$SBX6/marks/sudo")" -eq 1 ] && [ "$(wc -l <"$SBX6/marks/pipx")" -eq 1 ] &&
    [ -x "$SBX6/.local/bin/crosshair" ] && [ -L "$SBX6/.local/bin/esbmc" ] &&
    ! printf '%s\n' "$out" | grep -q '缺失运行时工具'; then pass; else fail "pipx 代装 sudo恰1+pipx恰1+复检过 (rc=$rc)"; fi

echo "passed=$passed failed=$failed"
[ "$failed" -eq 0 ]
