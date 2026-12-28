#!/usr/bin/env bash
# tests/manifest-selftest.sh — deploy/manifest.json 双向校验（A1-A4）：
# A1 manifest 声明的每个 symlink 挂载真实存在且 realpath==声明源
# A2 运行面每条目被 mounts 覆盖或列 unmanaged 例外表（防漏盘）；磁盘非链接条目必须标 mode=copy
# A3 manifest copy 件磁盘在位且未变 symlink（零部署形态变更哨）
# A4 JSON 可解析＋结构字段齐（mounts 五字段/mode 枚举/harness_scope；repo_components status 枚举；unmanaged 串数组）
set -u
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
M="${MANIFEST_OVERRIDE:-$REPO/deploy/manifest.json}" # --probe 子进程经此指向篡改副本
fail=0

# --probe：负向探针自证——4 场景各篡改临时副本断言变红，防恒绿摆设（子进程不带 --probe 防重入）
if [ "${1:-}" = "--probe" ]; then
    T="$(mktemp -d /tmp/opencode/manifest-probe.XXXXXX 2>/dev/null)" || T="$(mktemp -d)"
    prc=0 # /tmp/opencode 缺席机器回退系统默认 tmp
    if bash "$REPO/tests/manifest-selftest.sh" >/dev/null 2>&1; then :; else
        echo "probe 前置：主体校验非绿，探针前提不成立（face↔manifest 不一致）"
        prc=1
    fi
    mk() {
        jq "$2" "$REPO/deploy/manifest.json" >"$T/$1" || {
            echo "probe $1 制备失败"
            prc=1; return
        }
        if MANIFEST_OVERRIDE="$T/$1" bash "$REPO/tests/manifest-selftest.sh" >/dev/null 2>&1; then
            echo "probe $1 未变红（恒绿摆设）"
            prc=1
        fi
    }
    mk p1-a1 '(.mounts[]|select(.mode=="symlink")|.source)="/coding-gates/XX/XX"' # A1 realpath≠声明源
    mk p2-a2 'del(.mounts[0])'                                                    # A2 磁盘条目未被覆盖
    mk p3-a3 '(.mounts[]|select(.mode=="copy")|.mode)="symlink"'                  # A2/A3 磁盘非链接而声明 symlink
    mk p4-a4 'del(.mounts[0].mode)'                                               # A4 字段缺失（mode 缺则 A1/A2/A3 全放行）
    rm -rf "$T"
    [ $prc -eq 0 ] && echo "probe: 4 场景全红 ✓"; exit $prc
fi
chk() { if [ "$2" -eq 0 ]; then echo "PASS $1"; else
    fail=$((fail + 1))
    echo "FAIL $1"
fi; }

FACE="$(jq -r '.plugins_face' "$M" 2>/dev/null)"
FACE="${FACE/#\~/$HOME}" # 挂载面单一真源取自 manifest（~ 展开）

# A4 结构
bad4="$(jq -r '.mounts[]|. as $o|select(["component","mount","mode","source","harness_scope"]|any(. as $k|$o|has($k)|not))|.mount' "$M" 2>/dev/null)" # 数组字面量逐键 has()；旧字符串流迭代版 jq rc=5 成死代码
bad4+="$(jq -r '.mounts[]|select(((.mode=="symlink" or .mode=="copy") and .harness_scope=="opencode")|not)|.mount' "$M" 2>/dev/null)"
bad4+="$(jq -r '.repo_components[]|. as $o|select((["component","path","status"]|any(. as $k|$o|has($k)|not)) or ((.status=="deployed" or .status=="pending")|not))|.component' "$M" 2>/dev/null)"
bad4+="$(jq -r '.unmanaged[]|select(type!="string")' "$M" 2>/dev/null)"
jq -e '.version and .plugins_face and (.mounts|type=="array") and (.repo_components|type=="array") and (.unmanaged|type=="array")' "$M" >/dev/null 2>&1 || bad4+="顶层键缺失/JSON 不可解析"
a4rc=0
[ -z "$bad4" ] || {
    a4rc=1
    echo "A4 详情: $bad4"
}
chk "A4 JSON 可解析＋结构字段齐" $a4rc

# A1 symlink 挂载在位且指向声明源
a1rc=0
while IFS=$'\t' read -r mnt src; do
    real="$(readlink -f "$FACE/$mnt" 2>/dev/null || true)"
    if [ ! -L "$FACE/$mnt" ]; then
        echo "A1 详情: $mnt 不在位/非链接"
        a1rc=1
    elif [ "$real" != "$src" ]; then
        echo "A1 详情: $mnt realpath=$real ≠ 声明 $src"
        a1rc=1
    fi
done < <(jq -r '.mounts[]|select(.mode=="symlink")|[.mount,.source]|@tsv' "$M" 2>/dev/null)
chk "A1 symlink 挂载在位且指向声明源" $a1rc

# A3 copy 件磁盘在位且未变 symlink
a3rc=0
while IFS= read -r mnt; do
    if [ -L "$FACE/$mnt" ] || [ ! -e "$FACE/$mnt" ]; then
        echo "A3 详情: $mnt 磁盘缺失或为 symlink 而 manifest 标 copy"
        a3rc=1
    fi
done < <(jq -r '.mounts[]|select(.mode=="copy")|.mount' "$M" 2>/dev/null)
chk "A3 copy 件磁盘在位且未变 symlink" $a3rc

# A2 运行面全条目覆盖（manifest∪unmanaged 双向：未盘新条目即红，防漏盘）
a2rc=0
while IFS= read -r name; do
    declared="$(jq -r --arg n "$name" '.mounts[]|select(.mount==$n)|.mode' "$M" 2>/dev/null)"
    inun="$(jq -r --arg n "$name" 'any(.unmanaged[]; .==$n)' "$M" 2>/dev/null)" # index-0 命中与未命中在 length 下碰撞，改布尔 any
    if [ -z "$declared" ] && [ "$inun" != "true" ]; then
        echo "A2 详情: $name 未被 manifest 覆盖且不在 unmanaged"
        a2rc=1 # select 无命中 jq 输出空串（非 null）
    elif [ -n "$declared" ] && [ ! -L "$FACE/$name" ] && [ "$declared" != "copy" ]; then
        echo "A2 详情: $name 磁盘非链接而 manifest mode=$declared"
        a2rc=1
    fi
done < <(find "$FACE" -mindepth 1 -maxdepth 1 -printf '%f\n' 2>/dev/null | sort)
chk "A2 运行面全条目被覆盖（manifest∪unmanaged）" $a2rc

if [ $fail -eq 0 ]; then echo "manifest-selftest: 全绿"; else echo "manifest-selftest: $fail 项失败"; fi
exit $fail
