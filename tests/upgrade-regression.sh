#!/usr/bin/env bash
# tests/upgrade-regression.sh — opencode 升级兼容聚合回归：glob 聚合 bash 跑 tests/*-selftest.sh，
# 任一非零→列失败项退出非零；全绿→写指纹 ${UPGRADE_SENTINEL_HOME:-~/.local/share/opencode
# /upgrade-sentinel}/last-ok-version（绿才更新红不更新）。export UPGRADE_REGRESSION_ACTIVE=1
# 供 selftest 免递归重跑 A7。
set -u
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$REPO" || exit 1
export UPGRADE_REGRESSION_ACTIVE=1
SENTINEL_HOME="${UPGRADE_SENTINEL_HOME:-$HOME/.local/share/opencode/upgrade-sentinel}"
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
if [ "$pass" -eq 0 ]; then
  echo "upgrade-regression: tests/*-selftest.sh 为空＝回归面损坏，按红处理（指纹不更新）" >&2
  exit 1
fi
if [ "${#failed[@]}" -gt 0 ]; then
  echo "----------------------------------------"
  echo "upgrade-regression: ${#failed[@]} 失败 / $pass 通过：${failed[*]}"
  exit 1
fi
ver="$(opencode --version 2>/dev/null | head -1)"
if [ -z "$ver" ]; then
  echo "upgrade-regression: 全绿（$pass 通过），但 opencode --version 不可达，指纹未更新（fail-open）" >&2
  exit 0
fi
mkdir -p "$SENTINEL_HOME"
printf '%s\n' "$ver" > "$SENTINEL_HOME/.last-ok-version.tmp" && mv "$SENTINEL_HOME/.last-ok-version.tmp" "$SENTINEL_HOME/last-ok-version"
echo "upgrade-regression: 全绿（$pass 通过），指纹更新 → $ver"
