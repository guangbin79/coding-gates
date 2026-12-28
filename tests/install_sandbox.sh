#!/usr/bin/env bash
# install_sandbox.sh — install.sh 离线自测：沙箱 HOME=mktemp，
# 断言三目标部署落点/幂等重跑/异源守卫，passed=N failed=M，FAIL 非零退出。
set -u

# 铁律 C：沙箱路径绝不触发真实安装——install.sh 自动安装一律经此开关走纯提示分支（A册终闸 F1 结构闭合）
export GATES_AUTO_INSTALL=0

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
passed=0 failed=0

pass() { passed=$((passed + 1)); }
fail() {
    failed=$((failed + 1))
    echo "FAIL: $*"
}

# points_into_repo <路径>：readlink -f 后落在本仓内
points_into_repo() {
    local cur
    cur="$(readlink -f "$1" 2>/dev/null)" || return 1
    case "$cur" in "$REPO" | "$REPO"/*) return 0 ;; esac
    return 1
}

SBX="$(mktemp -d)"
SBX2="$(mktemp -d)"
SBX3="$(mktemp -d)"
SBX4="$(mktemp -d)"
SBX5="$(mktemp -d)"
SBX6="$(mktemp -d)"
trap 'rm -rf "$SBX" "$SBX2" "$SBX3" "$SBX4" "$SBX5" "$SBX6"' EXIT

# ---- 1. req-gate 沙箱部署：退出 0，三 symlink 存在且落在本仓 ----
if HOME="$SBX" bash "$REPO/install.sh" req-gate >/dev/null 2>&1; then
    pass
else
    fail "req-gate install 退出 0"
fi
for f in \
    "$SBX/.config/opencode/plugins/req-gate-enforcer.ts" \
    "$SBX/.config/opencode/commands/req-gate.md" \
    "$SBX/.local/bin/req-check"; do
    if points_into_repo "$f"; then pass; else fail "req-gate symlink 落在本仓: $f"; fi
done

# ---- 2. req-gate 幂等重跑 ----
if HOME="$SBX" bash "$REPO/install.sh" req-gate >/dev/null 2>&1; then
    pass
else
    fail "req-gate 幂等重跑退出 0"
fi

# ---- 3. req-gate 异源守卫：预置异源目标 → 退出 1 且输出含拒绝覆盖 ----
# 先摘本仓链接再落异源文件——直接 echo > 会沿 symlink 写穿污染仓内源
mkdir -p "$SBX/.config/opencode/plugins"
rm -f "$SBX/.config/opencode/plugins/req-gate-enforcer.ts"
echo foreign >"$SBX/.config/opencode/plugins/req-gate-enforcer.ts"
out="$(HOME="$SBX" bash "$REPO/install.sh" req-gate 2>&1)"
rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -q '拒绝覆盖'; then
    pass
else
    fail "req-gate 异源目标拒绝覆盖 (rc=$rc)"
fi

# ---- 4. review-loop 同款三查（部署 2 symlink）----
if HOME="$SBX2" bash "$REPO/install.sh" review-loop >/dev/null 2>&1; then
    pass
else
    fail "review-loop install 退出 0"
fi
for f in \
    "$SBX2/.config/opencode/plugins/review-loop-trigger.ts" \
    "$SBX2/.config/opencode/commands/review-loop.md"; do
    if points_into_repo "$f"; then pass; else fail "review-loop symlink 落在本仓: $f"; fi
done
if HOME="$SBX2" bash "$REPO/install.sh" review-loop >/dev/null 2>&1; then
    pass
else
    fail "review-loop 幂等重跑退出 0"
fi
mkdir -p "$SBX2/.config/opencode/plugins"
rm -f "$SBX2/.config/opencode/plugins/review-loop-trigger.ts"
echo foreign >"$SBX2/.config/opencode/plugins/review-loop-trigger.ts"
out="$(HOME="$SBX2" bash "$REPO/install.sh" review-loop 2>&1)"
rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -q '拒绝覆盖'; then
    pass
else
    fail "review-loop 异源目标拒绝覆盖 (rc=$rc)"
fi

# ---- 5. goal-gate 同款三查（部署 1 symlink：skills 目录链）----
if HOME="$SBX3" bash "$REPO/install.sh" goal-gate >/dev/null 2>&1; then
    pass
else
    fail "goal-gate install 退出 0"
fi
if points_into_repo "$SBX3/.config/opencode/skills/goal-gate"; then
    pass
else
    fail "goal-gate symlink 落在本仓: $SBX3/.config/opencode/skills/goal-gate"
fi
if HOME="$SBX3" bash "$REPO/install.sh" goal-gate >/dev/null 2>&1; then
    pass
else
    fail "goal-gate 幂等重跑退出 0"
fi
# 异源目标用真目录（部署形态即目录链）：rm -rf 摘本仓链再落异源目录
rm -rf "$SBX3/.config/opencode/skills/goal-gate"
mkdir -p "$SBX3/.config/opencode/skills/goal-gate"
echo foreign >"$SBX3/.config/opencode/skills/goal-gate/SKILL.md"
out="$(HOME="$SBX3" bash "$REPO/install.sh" goal-gate 2>&1)"
rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -q '拒绝覆盖'; then
    pass
else
    fail "goal-gate 异源目标拒绝覆盖 (rc=$rc)"
fi

# ---- 6. review-loop OpenCodeReview 前置探测：缺失 stderr 提示不拦，补齐即静默 ----
# PATH 收窄隔离真机 /usr/local/bin/ocr；空沙箱＝ocr CLI 与插件文件均缺
out="$(PATH="/usr/bin:/bin" HOME="$SBX4" bash "$REPO/install.sh" review-loop 2>&1)"
rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q 'OpenCodeReview'; then
    pass
else
    fail "review-loop 缺失 OpenCodeReview 提示不拦 (rc=$rc)"
fi
mkdir -p "$SBX4/stubbin" "$SBX4/.config/opencode/plugins"
printf '#!/usr/bin/env bash\n' >"$SBX4/stubbin/ocr"
chmod +x "$SBX4/stubbin/ocr"
echo stub >"$SBX4/.config/opencode/plugins/open-code-review.ts"
out="$(PATH="$SBX4/stubbin:/usr/bin:/bin" HOME="$SBX4" bash "$REPO/install.sh" review-loop 2>&1)"
rc=$?
if [ "$rc" -eq 0 ] && ! printf '%s\n' "$out" | grep -q 'OpenCodeReview'; then
    pass
else
    fail "review-loop 补齐 OpenCodeReview 后静默 (rc=$rc)"
fi

# ---- 7. syntax-check 同款三查（部署 1 symlink）＋ python3/bun 探测（Req: F001）----
if HOME="$SBX5" bash "$REPO/install.sh" syntax-check >/dev/null 2>&1; then
    pass
else
    fail "syntax-check install 退出 0"
fi
if points_into_repo "$SBX5/.config/opencode/plugins/syntax-check.ts"; then
    pass
else
    fail "syntax-check symlink 落在本仓: $SBX5/.config/opencode/plugins/syntax-check.ts"
fi
if HOME="$SBX5" bash "$REPO/install.sh" syntax-check >/dev/null 2>&1; then
    pass
else
    fail "syntax-check 幂等重跑退出 0"
fi
# python3 探测：stubbin 只放安装器自身所需外部件（无 python3）→ 缺失 stderr 提示不拦、退出 0
mkdir -p "$SBX5/stubbin"
for t in bash dirname mkdir readlink ln; do ln -s "$(command -v "$t")" "$SBX5/stubbin/$t"; done
out="$(PATH="$SBX5/stubbin" HOME="$SBX5" bash "$REPO/install.sh" syntax-check 2>&1)"
rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q 'python3'; then
    pass
else
    fail "syntax-check 缺失 python3 提示不拦 (rc=$rc)"
fi
# python3 探测正向：stubbin 补 python3 → 提示消失（在位→静默；无 python3 的构建机跳过此向）
if command -v python3 >/dev/null 2>&1; then
    ln -s "$(command -v python3)" "$SBX5/stubbin/python3"
    out="$(PATH="$SBX5/stubbin" HOME="$SBX5" bash "$REPO/install.sh" syntax-check 2>&1)"
    rc=$?
    if [ "$rc" -eq 0 ] && ! printf '%s\n' "$out" | grep -q 'python3'; then
        pass
    else
        fail "syntax-check 补齐 python3 后静默 (rc=$rc)"
    fi
fi
# bun 探测：缺 → stderr 提示含 bun、退出 0（恒不拦截、无映射不代装）；stubbin 补 bun → bun 字样消失
out="$(PATH="$SBX5/stubbin" HOME="$SBX5" bash "$REPO/install.sh" syntax-check 2>&1)"
rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q 'bun'; then pass; else fail "syntax-check 缺失 bun 提示不拦 (rc=$rc)"; fi
if command -v bun >/dev/null 2>&1; then
    ln -s "$(command -v bun)" "$SBX5/stubbin/bun"
    out="$(PATH="$SBX5/stubbin" HOME="$SBX5" bash "$REPO/install.sh" syntax-check 2>&1)"
    rc=$?
    if [ "$rc" -eq 0 ] && ! printf '%s\n' "$out" | grep -q 'bun'; then pass; else fail "syntax-check 补齐 bun 后静默 (rc=$rc)"; fi
fi
# 异源守卫：预置异源目标 → 退出 1 且输出含拒绝覆盖（§1/4/5 同款第三查；置于 stubbin 双向之后不破坏 rc=0 期望）
rm -f "$SBX5/.config/opencode/plugins/syntax-check.ts"
echo foreign >"$SBX5/.config/opencode/plugins/syntax-check.ts"
out="$(HOME="$SBX5" bash "$REPO/install.sh" syntax-check 2>&1)"
rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -q '拒绝覆盖'; then
    pass
else
    fail "syntax-check 异源目标拒绝覆盖 (rc=$rc)"
fi

# ---- 8. ocr-lint-rules 同款三查＋沙箱全局层实弹探针 ----
if HOME="$SBX6" bash "$REPO/install.sh" ocr-lint-rules >/dev/null 2>&1; then
    pass
else
    fail "ocr-lint-rules install 退出 0"
fi
if points_into_repo "$SBX6/.opencodereview/rule.json"; then
    pass
else
    fail "ocr-lint-rules symlink 落在本仓: $SBX6/.opencodereview/rule.json"
fi
if HOME="$SBX6" bash "$REPO/install.sh" ocr-lint-rules >/dev/null 2>&1; then
    pass
else
    fail "ocr-lint-rules 幂等重跑退出 0"
fi
# ocr 缺位预警不拦（ocr_rules_hint 负分支，§7 stubbin 同款、机器无关）：退出 0 且 stderr 含预警行
mkdir -p "$SBX6/stubbin"
for t in bash dirname mkdir readlink ln; do ln -s "$(command -v "$t")" "$SBX6/stubbin/$t"; done
out="$(PATH="$SBX6/stubbin" HOME="$SBX6" bash "$REPO/install.sh" ocr-lint-rules 2>&1)"
rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q 'ocr CLI 不在 PATH'; then pass; else fail "ocr-lint-rules 缺位 ocr 预警不拦 (rc=$rc)"; fi
# ocr 在位正向：stubbin 补假 ocr（正向分支只 echo 提示不调 ocr，机器无关；§6 双向同款）→ 完成提示出现
printf '#!/usr/bin/env bash\n' >"$SBX6/stubbin/ocr"
chmod +x "$SBX6/stubbin/ocr"
out="$(PATH="$SBX6/stubbin" HOME="$SBX6" bash "$REPO/install.sh" ocr-lint-rules 2>&1)"
rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q '部署完成'; then pass; else fail "ocr-lint-rules 在位完成提示 (rc=$rc)"; fi
# 沙箱全局层实弹探针：HOME 沙箱部署后 ocr rules check 经 ~/.opencodereview/rule.json 命中种子规则
if command -v ocr >/dev/null 2>&1; then
    gout="$(cd "$REPO" && HOME="$SBX6" ocr rules check install.sh 2>&1)" # stderr 一并入 gout：失败时诊断可见
    if printf '%s\n' "$gout" | grep -q 'Source: Global' && printf '%s\n' "$gout" | grep -qF 'shell 纪律'; then
        pass
    else
        fail "ocr-lint-rules 沙箱全局层命中种子规则: $(printf '%s' "$gout" | head -3)"
    fi
else
    echo "skip: ocr-lint-rules 全局层实弹探针（ocr 不在 PATH）"
fi
# 异源守卫：预置异源目标 → 退出 1 且输出含拒绝覆盖（§1/4/5/7 同款第三查）
rm -f "$SBX6/.opencodereview/rule.json"
echo foreign >"$SBX6/.opencodereview/rule.json"
out="$(HOME="$SBX6" bash "$REPO/install.sh" ocr-lint-rules 2>&1)"
rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -q '拒绝覆盖'; then
    pass
else
    fail "ocr-lint-rules 异源目标拒绝覆盖 (rc=$rc)"
fi

# ---- 9. ts-guard 沙箱仓部署：hooksPath 未设落 .git/hooks；已设进其目录链；异源拒绝；幂等 ----
SBXREPO="$SBX6/ts-guard-repo"
git init -q "$SBXREPO"
if HOME="$SBX6" GATES_TS_GUARD_REPO="$SBXREPO" bash "$REPO/install.sh" ts-guard >/dev/null 2>&1; then
    pass
else
    fail "ts-guard install 退出 0"
fi
if points_into_repo "$SBXREPO/.git/hooks/pre-commit"; then
    pass
else
    fail "ts-guard pre-commit 落 .git/hooks 且指向本仓: $SBXREPO/.git/hooks/pre-commit"
fi
# 部署可执行位：git find_hook 对非可执行钩子静默跳过＝闸无声 no-op（评审 R1 ⑨⑪）
if [ -x "$SBXREPO/.git/hooks/pre-commit" ]; then
    pass
else
    fail "ts-guard pre-commit 可执行位: $SBXREPO/.git/hooks/pre-commit"
fi
# 幂等重跑（同配置：hooksPath 未设二次重跑，评审 R1 ⑤）
if HOME="$SBX6" GATES_TS_GUARD_REPO="$SBXREPO" bash "$REPO/install.sh" ts-guard >/dev/null 2>&1; then
    pass
else
    fail "ts-guard 幂等重跑退出 0"
fi
# 非 git 仓 fail-open：GATES_TS_GUARD_REPO 指非仓目录 → 退出 0＋提示（评审 R1 ⑤可选臂）
out="$(HOME="$SBX6" GATES_TS_GUARD_REPO="$SBX6" bash "$REPO/install.sh" ts-guard 2>&1)"
rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q '非 git 仓'; then
    pass
else
    fail "ts-guard 非 git 仓 fail-open (rc=$rc)"
fi
# hooksPath 已设形态：进其目录链（review-loop ensureHooks 自配 review-loop/hooks 共存形态同构）
git -C "$SBXREPO" config core.hooksPath chainedhooks
if HOME="$SBX6" GATES_TS_GUARD_REPO="$SBXREPO" bash "$REPO/install.sh" ts-guard >/dev/null 2>&1 &&
    points_into_repo "$SBXREPO/chainedhooks/pre-commit"; then
    pass
else
    fail "ts-guard hooksPath 已设进目录链: $SBXREPO/chainedhooks/pre-commit"
fi
# 异源 pre-commit 保全：清本仓链接落异源文件 → 退出 1 且输出含拒绝覆盖
rm -f "$SBXREPO/chainedhooks/pre-commit"
echo foreign >"$SBXREPO/chainedhooks/pre-commit"
out="$(HOME="$SBX6" GATES_TS_GUARD_REPO="$SBXREPO" bash "$REPO/install.sh" ts-guard 2>&1)"
rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -q '拒绝覆盖'; then
    pass
else
    fail "ts-guard 异源 pre-commit 拒绝覆盖 (rc=$rc)"
fi

echo "passed=$passed failed=$failed"
[ "$failed" -eq 0 ]
