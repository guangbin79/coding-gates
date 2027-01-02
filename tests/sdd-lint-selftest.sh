#!/usr/bin/env bash
# sdd-lint selftest: 8 cases against sdd-lint/sdd-lint.sh — six mandated (legal green / missing
# Dispatch / forward depends-on / nonexistent id / empty accept / bad parallel-safe) + R3 mismatch + no-arg default (dir missing → exit 0).
set -u

HERE=$(cd "$(dirname "$0")/.." && pwd)
LINT="$HERE/sdd-lint/sdd-lint.sh"
FIX=$(mktemp -d)
trap 'rm -rf "$FIX"' EXIT
fails=0
total=0

check() { # <name> <want_exit> <file>
    local name=$1 want=$2 file=$3 rc=0
    "$LINT" "$file" >/dev/null 2>&1 || rc=$?
    total=$((total + 1))
    if [ "$rc" -eq "$want" ]; then
        echo "PASS $name (exit $rc)"
    else
        echo "FAIL $name: want exit $want, got $rc"
        "$LINT" "$file" | sed 's/^/    | /'
        fails=$((fails + 1))
    fi
}

dline() { # <id> <deps> <accept> <parallel-safe> — 合法形态 Dispatch 行
    printf '**Dispatch:** id: %s | depends-on: %s | accept: `%s` | parallel-safe: %s\n' "$1" "$2" "$3" "$4"
}

# 1. 合法计划（两任务向后依赖）→ 绿
{
    printf '# Plan\n\n'
    printf '### Task 1: A\n\n'
    dline 1 none 'bash tests/a.sh' yes
    printf '\n### Task 2: B\n\n'
    dline 2 1 'bash tests/b.sh' no
} >"$FIX/legal.md"
check legal-green 0 "$FIX/legal.md"

# 2. 任务块缺 Dispatch 行 → R1 红
{
    printf '### Task 1: A\n\nbody\n'
} >"$FIX/missing.md"
check missing-dispatch 1 "$FIX/missing.md"

# 3. depends-on 前向引用（1 依赖 2）→ R4 红
{
    printf '### Task 1: A\n\n'
    dline 1 2 'bash tests/a.sh' yes
    printf '\n### Task 2: B\n\n'
    dline 2 none 'bash tests/b.sh' no
} >"$FIX/forward.md"
check forward-dep 1 "$FIX/forward.md"

# 4. depends-on 引用不存在 id（仅 Task 2，依赖 1）→ R4 红
{
    printf '### Task 2: B\n\n'
    dline 2 1 'bash tests/b.sh' no
} >"$FIX/ghost.md"
check nonexistent-id 1 "$FIX/ghost.md"

# 5. accept 空（反引号内无命令）→ R5 红
{
    printf '### Task 1: A\n\n'
    dline 1 none '' yes
} >"$FIX/empty-accept.md"
check empty-accept 1 "$FIX/empty-accept.md"

# 6. parallel-safe 非法值 → R6 红
{
    printf '### Task 1: A\n\n'
    dline 1 none 'bash tests/a.sh' maybe
} >"$FIX/bad-ps.md"
check bad-parallel-safe 1 "$FIX/bad-ps.md"

# 7. id 与任务号不一致 → R3 红
{
    printf '### Task 1: A\n\n'
    dline 2 none 'bash tests/a.sh' yes
} >"$FIX/id-mismatch.md"
check id-mismatch 1 "$FIX/id-mismatch.md"

# 8. 无参缺省：docs/superpowers/plans 目录不存在 → 提示退出 0
rc=0
(cd "$FIX" && "$LINT") >/dev/null 2>&1 || rc=$?
total=$((total + 1))
if [ "$rc" -eq 0 ]; then
    echo "PASS noarg-missing-dir (exit 0)"
else
    echo "FAIL noarg-missing-dir: want exit 0, got $rc"
    fails=$((fails + 1))
fi

if [ "$fails" -gt 0 ]; then
    echo "sdd-lint-selftest: $fails case(s) FAILED"
    exit 1
fi
echo "sdd-lint-selftest: all $total cases passed"
