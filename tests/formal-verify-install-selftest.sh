#!/usr/bin/env bash
# formal-verify-install-selftest.sh — install.sh fv 代装离线自测：HOME=mktemp＋PATH 全 hermetic；stub curl/unzip/pipx/sha256sum 追加标记替代真实下载安装（unzip 仿真解压、pipx 落假 crosshair 供复检）。
set -u
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
passed=0 failed=0
pass() { passed=$((passed + 1)); }
fail() {
    failed=$((failed + 1))
    echo "FAIL: $*"
}
SBX="$(mktemp -d)" SBX2="$(mktemp -d)"
trap 'rm -rf "$SBX" "$SBX2"' EXIT

# stubbin：安装器 fv 分支所需外部件真身软链（含 chmod——stub 自身要用）＋curl/unzip/pipx 替身
mk_stubbin() {
    local s="$1" m="$2"
    mkdir -p "$s/stubbin" "$m" "$s/.local/bin"
    for t in bash chmod dirname mkdir readlink ln rm mktemp uname; do ln -s "$(command -v "$t")" "$s/stubbin/$t"; done
    printf '#!/usr/bin/env bash\necho curl >> %q/curl\n' "$m" >"$s/stubbin/curl"
    printf '#!/usr/bin/env bash\necho unzip >> %q/unzip\nmkdir -p %q/release/bin\nprintf "#!/usr/bin/env bash\\n" > %q/release/bin/esbmc\nchmod +x %q/release/bin/esbmc\n' "$m" "$s/.local/opt/esbmc-v8.9" "$s/.local/opt/esbmc-v8.9" "$s/.local/opt/esbmc-v8.9" >"$s/stubbin/unzip"
    printf '#!/usr/bin/env bash\necho pipx >> %q/pipx\nprintf "#!/usr/bin/env bash\\n" > %q/.local/bin/crosshair\nchmod +x %q/.local/bin/crosshair\n' "$m" "$s" "$s" >"$s/stubbin/pipx"
    printf '#!/usr/bin/env bash\necho sha256sum >> %q/sha256sum\nexit 0\n' "$m" >"$s/stubbin/sha256sum"
    chmod +x "$s/stubbin/curl" "$s/stubbin/unzip" "$s/stubbin/pipx" "$s/stubbin/sha256sum"
}

# ---- 1. GATES_AUTO_INSTALL=0 豁免：零安装尝试（无标记）＋两软链照常＋纯提示 ----
mk_stubbin "$SBX" "$SBX/marks"
out="$(PATH="$SBX/stubbin:$SBX/.local/bin" GATES_AUTO_INSTALL=0 HOME="$SBX" bash "$REPO/install.sh" formal-verify 2>&1)"
rc=$?
if [ "$rc" -eq 0 ] && [ ! -e "$SBX/marks/curl" ] && [ ! -e "$SBX/marks/unzip" ] && [ ! -e "$SBX/marks/pipx" ] &&
    printf '%s\n' "$out" | grep -q 'esbmc.*crosshair' && [ -L "$SBX/.config/opencode/skills/formal-verify" ] && [ -L "$SBX/.local/bin/formal-verify" ]; then pass; else
    fail "GATES_AUTO_INSTALL=0 零尝试+软链+提示 (rc=$rc)"
fi

# ---- 2. 开关缺省＋依赖缺失：stub 被调（§1 零尝试故标记恰各 1）＋复检过无提示 ----
out="$(PATH="$SBX/stubbin:$SBX/.local/bin" HOME="$SBX" bash "$REPO/install.sh" formal-verify 2>&1)"
rc=$?
if [ "$rc" -eq 0 ] && [ "$(wc -l <"$SBX/marks/curl")" -eq 1 ] && [ "$(wc -l <"$SBX/marks/unzip")" -eq 1 ] && [ "$(wc -l <"$SBX/marks/pipx")" -eq 1 ] &&
    [ "$(wc -l <"$SBX/marks/sha256sum")" -eq 1 ] && [ -L "$SBX/.local/bin/esbmc" ] && ! printf '%s\n' "$out" | grep -q '缺失运行时工具'; then pass; else fail "缺省代装 stub 被调+复检过 (rc=$rc)"; fi

# ---- 3. 依赖已在位（fakebin 前置 PATH 注入假 esbmc/crosshair）：零安装尝试 ----
mk_stubbin "$SBX2" "$SBX2/marks"
mkdir -p "$SBX2/fakebin"
printf '#!/usr/bin/env bash\n' >"$SBX2/fakebin/esbmc"
printf '#!/usr/bin/env bash\n' >"$SBX2/fakebin/crosshair"
chmod +x "$SBX2/fakebin/"*
out="$(PATH="$SBX2/fakebin:$SBX2/stubbin:$SBX2/.local/bin" HOME="$SBX2" bash "$REPO/install.sh" formal-verify 2>&1)"
rc=$?
if [ "$rc" -eq 0 ] && [ ! -e "$SBX2/marks/curl" ] && [ ! -e "$SBX2/marks/unzip" ] && [ ! -e "$SBX2/marks/pipx" ] &&
    ! printf '%s\n' "$out" | grep -q '缺失运行时工具'; then pass; else fail "依赖已在位零安装尝试 (rc=$rc)"; fi

# ---- 4. 幂等重跑（PATH 摘 .local/bin→走已解压只补软链臂）：零重复下载 ----
out="$(PATH="$SBX/stubbin" HOME="$SBX" bash "$REPO/install.sh" formal-verify 2>&1)"
rc=$?
if [ "$rc" -eq 0 ] && [ "$(wc -l <"$SBX/marks/curl")" -eq 1 ] && [ "$(wc -l <"$SBX/marks/unzip")" -eq 1 ]; then pass; else fail "幂等重跑零重复下载 (rc=$rc)"; fi

echo "passed=$passed failed=$failed"
[ "$failed" -eq 0 ]
