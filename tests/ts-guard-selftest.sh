#!/usr/bin/env bash
# ts-guard-selftest：三断言——夹具仓 clean check 放行／dirty check 阻断／缺件 fail-open。
# 直调钩子源（不经 install.sh 部署；部署面覆盖在 tests/install_sandbox.sh 沙箱仓段）。
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOOK="$ROOT/ts-guard/pre-commit"
command -v bun >/dev/null 2>&1 || {
    echo "ts-guard-selftest: bun unavailable, abort"; exit 127
}
command -v git >/dev/null 2>&1 || {
    echo "ts-guard-selftest: git unavailable, abort"; exit 127
}
[ -f "$HOOK" ] || {
    echo "ts-guard-selftest: 钩子源缺失 $HOOK"; exit 1
}
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/ts-guard.XXXXXX")"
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
# mkrepo <dir> <check-script>：夹具仓（unborn HEAD 即可——rev-parse --show-toplevel 不依赖提交）
# ＋齐件：package.json check script＋node_modules/.bin tsc·biome 常规文件（stub）
mkrepo() {
    local d="$1" script="$2"
    git init -q "$d" && git -C "$d" config user.email t@t && git -C "$d" config user.name t
    printf '{"name":"fx","private":true,"scripts":{"check":"%s"}}\n' "$script" >"$d/package.json"
    mkdir -p "$d/node_modules/.bin"
    printf '#!/bin/sh\nexit 0\n' >"$d/node_modules/.bin/tsc"
    printf '#!/bin/sh\nexit 0\n' >"$d/node_modules/.bin/biome"
}

# ---- 断言①：clean check 放行（rc=0）----
mkrepo "$SCRATCH/clean" "true"
out="$(cd "$SCRATCH/clean" && bash "$HOOK" 2>&1)"
rc=$?
if [ "$rc" -eq 0 ]; then
    ok "clean check 放行"
else
    bad "clean check 放行（rc=$rc out=[$out]）"
fi

# ---- 断言②：dirty check 阻断（rc≠0＋check 尾部输出可见）----
mkrepo "$SCRATCH/dirty" "echo FIXTURE-DIRTY-MARKER >&2; false"
out="$(cd "$SCRATCH/dirty" && bash "$HOOK" 2>&1)"
rc=$?
if [ "$rc" -ne 0 ] && [[ "$out" == *FIXTURE-DIRTY-MARKER* ]] && [[ "$out" == *"commit 阻塞"* ]]; then
    ok "dirty check 阻断（rc=$rc，尾部输出＋阻塞行在场）"
else
    bad "dirty check 阻断（rc=$rc out=[$out]）"
fi

# ---- 断言③：缺件 fail-open（无 node_modules → rc=0＋stderr fail-open 行）----
mkrepo "$SCRATCH/missing" "true"
rm -rf "$SCRATCH/missing/node_modules"
out="$(cd "$SCRATCH/missing" && bash "$HOOK" 2>&1)"
rc=$?
if [ "$rc" -eq 0 ] && [[ "$out" == *"fail-open"* ]]; then
    ok "缺件 fail-open（rc=0＋stderr 提示在场）"
else
    bad "缺件 fail-open（rc=$rc out=[$out]）"
fi

# 断言③加固：无 check script 臂（package.json 去掉 check 键 → fail-open；评审 R1 ③）
mkrepo "$SCRATCH/noscript" "true"
printf '{"name":"fx","private":true}\n' >"$SCRATCH/noscript/package.json" # 无 check 键
out="$(cd "$SCRATCH/noscript" && bash "$HOOK" 2>&1)"
rc=$?
if [ "$rc" -eq 0 ] && [[ "$out" == *"fail-open"* ]]; then
    ok "无 check script fail-open"
else
    bad "无 check script fail-open（rc=$rc out=[$out]）"
fi

echo "passed=$PASS failed=$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
