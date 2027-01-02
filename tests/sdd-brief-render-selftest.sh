#!/usr/bin/env bash
# sdd-brief render selftest: fixture TSV 3 行（行1 前向引用行2，行3 引用不存在 id 9＝前向缺口）——
# 断言 exit 0 / 表头 / 拓扑序（2 在 1 前，缺口行 3 垫底）/ ⚠ 未满足标记 / 空输入空输出 /
# sdd-brief.sh <md> 端到端 / --tsv 直通。
set -u

HERE=$(cd "$(dirname "$0")/.." && pwd)
R="$HERE/sdd-brief/render.sh"
E="$HERE/sdd-brief/sdd-brief.sh"
FIX=$(mktemp -d)
trap 'rm -rf "$FIX"' EXIT
fails=0

ok() { echo "PASS $1"; }
bad() {
    echo "FAIL $1: $2"
    fails=$((fails + 1))
}

# id/title/depends-on/accept/parallel-safe；行3 的 [9] 输入中不存在
printf '1\t先行\t[2]\tbash a.sh | tee log\tyes\n2\t后续\t\tbash b.sh\tno\n3\t缺口\t[9]\tbash c.sh\tyes\n' >"$FIX/gap.tsv"

out=$(bash "$R" <"$FIX/gap.tsv") && ok render-exit0 || bad render-exit0 "render.sh 非零退出"

# 1. 表头
printf '%s\n' "$out" | head -1 | grep -q '^id  *depends-on  *title  *parallel  *accept$' &&
    ok header || bad header "首行 = $(printf '%s' "$out" | head -1)"

# 2. 拓扑序：2（被依赖者）在 1 前，缺口行 3 垫底
l1=$(printf '%s\n' "$out" | grep -n '^1 ' | cut -d: -f1)
l2=$(printf '%s\n' "$out" | grep -n '^2 ' | cut -d: -f1)
l3=$(printf '%s\n' "$out" | grep -n '^3 ' | cut -d: -f1)
[ -n "$l1" ] && [ -n "$l2" ] && [ -n "$l3" ] && [ "$l2" -lt "$l1" ] && [ "$l1" -lt "$l3" ] &&
    ok topo-order || bad topo-order "行号 l1=$l1 l2=$l2 l3=$l3"

# 3. 缺口行带 ⚠ 未满足
printf '%s\n' "$out" | grep -q '^3 .*⚠ 未满足' && ok gap-marker ||
    bad gap-marker "行 3 无 ⚠ 未满足: $(printf '%s' "$out" | grep '^3 ' || true)"

# 4. 满足依赖的行不带标记
printf '%s\n' "$out" | grep -E '^1 .*⚠|^2 .*⚠' && bad clean-rows "行 1/2 不应带标记" || ok clean-rows

# 5. 空输入 → 空输出 exit 0
empty=$(printf '' | bash "$R")
rrc=$?
[ "$rrc" -eq 0 ] && [ -z "$empty" ] && ok empty-input ||
    bad empty-input "rc=$rrc out=$empty"

# 6. 端到端 sdd-brief.sh <md>
cat >"$FIX/plan.md" <<'EOF'
# Plan

### Task 1: 先行任务

**Dispatch:** id: 1 | depends-on: none | accept: `bash tests/a.sh` | parallel-safe: yes

### Task 2: 后续任务

**Dispatch:** id: 2 | depends-on: [1] | accept: `bash tests/b.sh` | parallel-safe: no
EOF
e2e=$("$E" "$FIX/plan.md") && ok e2e-exit0 || bad e2e-exit0 "sdd-brief.sh 非零退出"
printf '%s\n' "$e2e" | grep -q '先行' && printf '%s\n' "$e2e" | grep -q '后续' &&
    ok e2e-rows || bad e2e-rows "端到端缺任务标题: $e2e"
ln -s "$E" "$FIX/sdd-brief" && "$FIX/sdd-brief" "$FIX/plan.md" >/dev/null && # 部署态：经 symlink 调用
    ok e2e-symlink || bad e2e-symlink "经部署 symlink 调用非零退出"

# 7. --tsv 直通 extract 输出（TSV 五字段）
tsv=$("$E" --tsv "$FIX/plan.md") && ok tsv-exit0 || bad tsv-exit0 "--tsv 非零退出"
[ "$(printf '%s\n' "$tsv" | grep -c .)" -eq 2 ] &&
    [ "$(printf '%s\n' "$tsv" | awk -F'\t' 'NF != 5 { c++ } END { print c + 0 }')" -eq 0 ] &&
    ok tsv-shape || bad tsv-shape "$tsv"

printf '1\tevil\033[31m\t\ta.sh\tyes\n' | bash "$R" | grep -q "$(printf '\033')" && bad sanitize "控制字符穿透输出面" || ok sanitize
[ "$fails" -eq 0 ] && echo "ALL PASS" || echo "$fails FAILED"
exit "$fails"
