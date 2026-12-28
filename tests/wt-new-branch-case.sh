#!/usr/bin/env bash
# wt-new-branch-case.sh — wt-new --branch 分支钉定自检：A1 钉定（目录公式合规＋分支＝钉定名＋WT-REGISTER-BRANCH 行恰一＋WT-REGISTER 行纯路径唯一）／A2 未指定回归（分支＝铸名＋零附加行）／A3 钉定分支已存在响亮失败＋零标记＋零残留。
# 用例读 wt-name-cases.tsv 共享夹具（缺席内嵌降级）；接入 selftest 验证链随 T3a 改造 wt-new-selftest 时并入（本单禁区）。
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WTNEW="$ROOT/bin/wt-new"
FIXTURE="$ROOT/tests/wt-name-cases.tsv"
command -v git >/dev/null 2>&1 || {
    echo "wt-new-branch-case: git unavailable, abort"; exit 127
}
[ -f "$FIXTURE" ] || FIXTURE="" # 夹具缺席→内嵌最小用例降级
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/wt-new-branch.XXXXXX")"
trap 'rm -rf "$SCRATCH"' EXIT
PASS=0
FAIL=0
ok() {
    PASS=$((PASS + 1))
    echo "ok: $1"
}
bad() {
    FAIL=$((FAIL + 1))
    echo "FAIL: $1"
}
marker_of() { printf '%s\n' "$1" | sed -n 's/^WT-REGISTER://p'; }
branch_of() { printf '%s\n' "$1" | sed -n 's/^WT-REGISTER-BRANCH://p'; }
if [ -n "$FIXTURE" ]; then # 首 ok 行做 A1/A3、次 ok 行做 A2（REPO 占位符替换实仓名 main）
    IN1="$(awk -F'\t' '$2=="ok"{print $1; exit}' "$FIXTURE")"
    EXP1="$(awk -F'\t' '$2=="ok"{print $3; exit}' "$FIXTURE")"
    IN2="$(awk -F'\t' '$2=="ok"{c++; if (c==2){print $1; exit}}' "$FIXTURE")"
    EXP2="$(awk -F'\t' '$2=="ok"{c++; if (c==2){print $3; exit}}' "$FIXTURE")"
else
    IN1=fix-login
    EXP1='^REPO__wt-fix-login__[0-9]{8}-[0-9a-f]{4}$'
    IN2=feat-y
    EXP2='^REPO__wt-feat-y__[0-9]{8}-[0-9a-f]{4}$'
fi
MAIN="$SCRATCH/main"
PIN=review-agtest
git init -q "$MAIN" && git -C "$MAIN" config user.email t@t && git -C "$MAIN" config user.name t
echo base >"$MAIN/tracked.txt" && git -C "$MAIN" add tracked.txt && git -C "$MAIN" commit -q -m "chore: init"
# A1 --branch 钉定：目录公式合规＋钉定分支在场且被 worktree 检出＋两标记行形状（恰一行，WT-REGISTER 行纯路径）
out1="$(bash "$WTNEW" -C "$MAIN" --branch "$PIN" "$IN1")"
rc1=$?
p1="$(marker_of "$out1")"
b1="$(branch_of "$out1")"
[ "$rc1" -eq 0 ] && [ -d "$p1" ] && printf '%s' "${p1##*/}" | grep -Eq "${EXP1/REPO/main}" &&
    git -C "$MAIN" rev-parse -q --verify "refs/heads/$PIN" >/dev/null && [ "$(git -C "$p1" symbolic-ref --short HEAD)" = "$PIN" ] &&
    [ "$b1" = "$PIN" ] && [ "$(printf '%s\n' "$out1" | grep -c '^WT-REGISTER-BRANCH:')" -eq 1 ] &&
    [ "$(printf '%s\n' "$out1" | grep -c '^WT-REGISTER:')" -eq 1 ] && ! printf '%s' "$out1" | grep -qE '^WT-REGISTER:.*'"$PIN" &&
    ok "A1 钉定：$p1 ＋分支 $PIN 在场且检出＋标记行形状合规" || bad "A1 异常: rc=$rc1 marker=$p1 b=$b1 out=$(printf '%s' "$out1" | tr '\n' '|')"
# A2 未指定回归：公式目录＋分支＝铸名（＝目录 basename）＋零 WT-REGISTER-BRANCH 行
out2="$(bash "$WTNEW" -C "$MAIN" "$IN2")"
rc2=$?
p2="$(marker_of "$out2")"
[ "$rc2" -eq 0 ] && [ -d "$p2" ] && printf '%s' "${p2##*/}" | grep -Eq "${EXP2/REPO/main}" &&
    git -C "$MAIN" rev-parse -q --verify "refs/heads/${p2##*/}" >/dev/null &&
    [ "$(git -C "$p2" symbolic-ref --short HEAD)" = "${p2##*/}" ] && [ -z "$(branch_of "$out2")" ] &&
    ok "A2 未指定回归：行为与现状一致（$p2 分支＝铸名，无附加标记行）" || bad "A2 异常: rc=$rc2 marker=$p2 out=$(printf '%s' "$out2" | tr '\n' '|')"
# A3 边界：钉定分支已存在（A1 已建 $PIN）→ 响亮失败＋零标记＋零残留（重掷后缀对钉定分支结构性无效）
n3=$(ls -d "$SCRATCH"/main__wt-* 2>/dev/null | wc -l)
out3="$(bash "$WTNEW" -C "$MAIN" --branch "$PIN" "$IN1" 2>/dev/null)"
rc3=$?
[ "$rc3" -ne 0 ] && [ "$n3" -eq "$(ls -d "$SCRATCH"/main__wt-* 2>/dev/null | wc -l)" ] && [ -z "$(marker_of "$out3")" ] && [ -z "$(branch_of "$out3")" ] &&
    ok "A3 钉定分支已存在：响亮失败＋零标记＋零残留" || bad "A3 异常: rc=$rc3 out=$(printf '%s' "$out3" | tr '\n' '|')"
echo "----------------------------------------"
[ "$FAIL" -eq 0 ] && echo "all $PASS cases passed" || {
    echo "pass=$PASS fail=$FAIL"; exit 1
}
