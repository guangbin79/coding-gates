#!/usr/bin/env bash
# tests/upgrade-regression.sh — opencode 升级兼容聚合回归：glob 聚合 bash 跑 tests/*-selftest.sh，
# 任一非零→列失败项退出非零；全绿→写指纹 ${UPGRADE_SENTINEL_HOME:-~/.local/share/opencode
# /upgrade-sentinel}/last-ok-version（红不更新；全绿但指纹写失败/版本不可达/HOME 缺失→fail-open
# 不写仍 exit 0）。export UPGRADE_REGRESSION_ACTIVE=1 供 selftest 免递归重跑 A7。
set -u
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$REPO" || exit 1
export UPGRADE_REGRESSION_ACTIVE=1
SENTINEL_HOME="${UPGRADE_SENTINEL_HOME:-${HOME:-}/.local/share/opencode/upgrade-sentinel}"
failed=()
pass=0
shopt -s nullglob
for t in tests/*-selftest.sh; do
    if out="$(bash "$t" 2>&1)"; then
        pass=$((pass + 1))
        echo "PASS $t"
    else
        failed+=("$t")
        echo "FAIL $t"
        printf '%s\n' "$out" | tail -15
    fi
done
if [ "$pass" -eq 0 ] && [ "${#failed[@]}" -eq 0 ]; then
    echo "upgrade-regression: tests/*-selftest.sh 为空＝回归面损坏，按红处理（指纹不更新）" >&2
    exit 1
fi
if [ "${#failed[@]}" -gt 0 ]; then
    echo "----------------------------------------"
    echo "upgrade-regression: ${#failed[@]} 失败 / $pass 通过：${failed[*]}"
    exit 1
fi
ver="$(opencode --version 2>/dev/null | awk 'NF{print;exit}')" # 取首个非空行：对齐插件端 stdout.trim().split("\n")[0]，防空行致 fail-open 永不消音
ver="${ver#"${ver%%[![:space:]]*}"}"
ver="${ver%"${ver##*[![:space:]]}"}" # 与插件端 trim 对齐，防 CRLF 尾白致指纹永不匹配
if [ -z "$ver" ] || { [ -z "${UPGRADE_SENTINEL_HOME:-}" ] && [ -z "${HOME:-}" ]; }; then
    echo "upgrade-regression: 全绿（$pass 通过），但 opencode --version 不可达或指纹目录不可定（HOME 缺失且无覆盖），指纹未更新（fail-open）" >&2
    exit 0
fi
tmp="$SENTINEL_HOME/.last-ok-version.$$" # 进程唯一：并发跑不互抢 tmp
if mkdir -p "$SENTINEL_HOME" && printf '%s\n' "$ver" >"$tmp" && mv "$tmp" "$SENTINEL_HOME/last-ok-version"; then
    echo "upgrade-regression: 全绿（$pass 通过），指纹更新 → $ver"
else
    rm -f "$tmp"
    echo "upgrade-regression: 全绿（$pass 通过），但指纹写入失败（fail-open，指纹未更新）" >&2
fi
