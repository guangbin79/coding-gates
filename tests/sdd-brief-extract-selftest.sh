#!/usr/bin/env bash
# sdd-brief extract selftest: 6 断言对 sdd-brief/extract.sh — 两任务行数 / 每行 5 字段 /
# none 依赖→空串 / [1] 依赖保留 / accept 管道符 round-trip / 不可读文件 exit 1。
set -u

HERE=$(cd "$(dirname "$0")/.." && pwd)
EX="$HERE/sdd-brief/extract.sh"
FIX=$(mktemp -d)
trap 'rm -rf "$FIX"' EXIT
fails=0

ok() { echo "PASS $1"; }
bad() {
    echo "FAIL $1: $2"
    fails=$((fails + 1))
}

cat >"$FIX/plan.md" <<'EOF'
# Plan

### Task 1: 先行任务

**Dispatch:** id: 1 | depends-on: none | accept: `bash tests/a.sh | tee log` | parallel-safe: yes

### Task 2: 后续任务

**Dispatch:** id: 2 | depends-on: [1] | accept: `bash tests/b.sh` | parallel-safe: no
EOF

out=$("$EX" "$FIX/plan.md") || bad extract-exit "extract.sh 非零退出"

# 1. 行数 = 2
rows=$(printf '%s\n' "$out" | grep -c .)
[ "$rows" -eq 2 ] && ok two-rows || bad two-rows "want 2 rows, got $rows"

# 2. 每行字段数 = 5
nf_bad=$(printf '%s\n' "$out" | awk -F'\t' 'NF != 5 { c++ } END { print c + 0 }')
[ "$nf_bad" -eq 0 ] && ok five-fields || bad five-fields "$nf_bad row(s) with NF != 5"

r1=$(printf '%s\n' "$out" | sed -n 1p)
r2=$(printf '%s\n' "$out" | sed -n 2p)

# 3. depends-on none → 空串
[ "$(printf '%s' "$r1" | awk -F'\t' '{print $3}')" = "" ] && ok none-empty ||
    bad none-empty "row1 field3 = $(printf '%s' "$r1" | awk -F'\t' '{print $3}')"

# 4. depends-on [1] 原样保留
[ "$(printf '%s' "$r2" | awk -F'\t' '{print $3}')" = "[1]" ] && ok dep-preserved ||
    bad dep-preserved "row2 field3 = $(printf '%s' "$r2" | awk -F'\t' '{print $3}')"

# 5. accept 含管道符 round-trip（字段不被 " | " 误切）
want='bash tests/a.sh | tee log'
got=$(printf '%s' "$r1" | awk -F'\t' '{print $4}')
[ "$got" = "$want" ] && ok pipe-roundtrip || bad pipe-roundtrip "want '$want', got '$got'"

# 6. 不可读文件 exit 1
"$EX" "$FIX/absent.md" >/dev/null 2>&1
rc=$?
[ "$rc" -eq 1 ] && ok unreadable-exit1 || bad unreadable-exit1 "want exit 1, got $rc"

[ "$fails" -eq 0 ] && echo "ALL PASS" || echo "$fails FAILED"
exit "$fails"
