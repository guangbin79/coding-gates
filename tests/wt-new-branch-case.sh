#!/usr/bin/env bash
# wt-new-branch-case.sh — wt-new --branch 分支钉定自检：A1 钉定（目录公式合规＋分支＝钉定名＋WT-REGISTER-BRANCH
# 行含钉定分支＋WT-REGISTER 行纯路径 janitor 契约）／A2 未指定回归（分支＝铸名＋零附加行）。读 wt-name-cases.tsv 夹具。
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WTNEW="$ROOT/bin/wt-new"
FIXTURE="$ROOT/tests/wt-name-cases.tsv"
command -v git >/dev/null 2>&1 || { echo "wt-new-branch-case: git unavailable, abort"; exit 127; }
[ -f "$FIXTURE" ] || FIXTURE="" # 夹具缺席→内嵌最小用例降级
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/wt-new-branch.XXXXXX")"
trap 'rm -rf "$SCRATCH"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "ok: $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL: $1"; }
marker_of() { printf '%s\n' "$1" | sed -n 's/^WT-REGISTER://p'; }
branch_of() { printf '%s\n' "$1" | sed -n 's/^WT-REGISTER-BRANCH://p'; }
if [ -n "$FIXTURE" ]; then # 首 ok 行做 A1、次 ok 行做 A2（REPO 占位符替换实仓名 main）
  IN1="$(awk -F'\t' '$2=="ok"{print $1; exit}' "$FIXTURE")"; EXP1="$(awk -F'\t' '$2=="ok"{print $3; exit}' "$FIXTURE")"
  IN2="$(awk -F'\t' '$2=="ok"{c++; if (c==2){print $1; exit}}' "$FIXTURE")"; EXP2="$(awk -F'\t' '$2=="ok"{c++; if (c==2){print $3; exit}}' "$FIXTURE")"
else
  IN1=fix-login; EXP1='^REPO__wt-fix-login__[0-9]{8}-[0-9a-f]{4}$'; IN2=feat-y; EXP2='^REPO__wt-feat-y__[0-9]{8}-[0-9a-f]{4}$'
fi
MAIN="$SCRATCH/main"
git init -q "$MAIN" && git -C "$MAIN" config user.email t@t && git -C "$MAIN" config user.name t
echo base > "$MAIN/tracked.txt" && git -C "$MAIN" add tracked.txt && git -C "$MAIN" commit -q -m "chore: init"
PIN=review-agtest
# A1 --branch 钉定：目录公式合规＋钉定分支在场且被 worktree 检出＋WT-REGISTER-BRANCH 行恰一行且 WT-REGISTER 行纯路径
out1="$(bash "$WTNEW" -C "$MAIN" --branch "$PIN" "$IN1")"; rc1=$?; p1="$(marker_of "$out1")"; b1="$(branch_of "$out1")"
[ "$rc1" -eq 0 ] && [ -d "$p1" ] && printf '%s' "${p1##*/}" | grep -Eq "${EXP1/REPO/main}" \
  && git -C "$MAIN" rev-parse -q --verify "refs/heads/$PIN" >/dev/null && [ "$(git -C "$p1" branch --show-current)" = "$PIN" ] \
  && [ "$b1" = "$PIN" ] && [ "$(printf '%s\n' "$out1" | grep -c '^WT-REGISTER-BRANCH:')" -eq 1 ] \
  && ! printf '%s' "$out1" | grep -qE '^WT-REGISTER:.*'"$PIN" \
  && ok "A1 钉定：目录公式合规 $p1 ＋分支 $PIN 在场且检出＋WT-REGISTER-BRANCH 恰一行＋WT-REGISTER 行纯路径" \
  || bad "A1 钉定异常: rc=$rc1 marker=$p1 branch_line=$b1 out=$(printf '%s' "$out1" | tr '\n' '|')"
# A2 未指定回归：公式目录＋分支＝铸名（＝目录 basename）＋零 WT-REGISTER-BRANCH 行
out2="$(bash "$WTNEW" -C "$MAIN" "$IN2")"; rc2=$?; p2="$(marker_of "$out2")"
[ "$rc2" -eq 0 ] && [ -d "$p2" ] && printf '%s' "${p2##*/}" | grep -Eq "${EXP2/REPO/main}" \
  && git -C "$MAIN" rev-parse -q --verify "refs/heads/${p2##*/}" >/dev/null \
  && [ "$(git -C "$p2" branch --show-current)" = "${p2##*/}" ] && [ -z "$(branch_of "$out2")" ] \
  && ok "A2 未指定回归：行为与现状一致（$p2 分支＝铸名，无附加标记行）" \
  || bad "A2 回归异常: rc=$rc2 marker=$p2 out=$(printf '%s' "$out2" | tr '\n' '|')"

echo "----------------------------------------"
[ "$FAIL" -eq 0 ] && echo "all $PASS cases passed" || { echo "pass=$PASS fail=$FAIL"; exit 1; }
