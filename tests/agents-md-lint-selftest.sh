#!/usr/bin/env bash
# agents-md-lint selftest: 8 explicit-arg fixtures + 9 target-resolution cases (no-arg git-root
# pick, worktree subdir, non-git fallback, missing-file fallback, explicit-arg priority,
# unset-HOME explicit arg, dash-leading filename) against agents-md-guard/agents-md-lint; sizes derive
# from lint constants.
# Violation fixtures expect exit 1; clean fixture expects exit 0.
set -u

HERE=$(cd "$(dirname "$0")/.." && pwd)
LINT="$HERE/agents-md-guard/agents-md-lint"
# Sizes derive from lint constants so cap changes track automatically (was: hardcoded 7000/250).
MAXB=$(sed -n 's/^MAXB=//p' "$LINT")
MAXBULLET=$(sed -n 's/^MAXBULLET=//p' "$LINT")
FIX=$(mktemp -d)
trap 'rm -rf "$FIX"' EXIT
fails=0
total=0

check() { # <name> <want_exit> <file>
  local name=$1 want=$2 file=$3 rc=0
  HOME=$FIX "$LINT" "$file" >/dev/null 2>&1 || rc=$?
  total=$((total + 1))
  if [ "$rc" -eq "$want" ]; then
    echo "PASS $name (exit $rc)"
  else
    echo "FAIL $name: want exit $want, got $rc"
    fails=$((fails + 1))
  fi
}

# 1. oversized: over MAXB (derives from lint constant)
head -c $((MAXB + 856)) /dev/zero | tr '\0' 'x' > "$FIX/oversized.md"
check oversized 1 "$FIX/oversized.md"

# 2. valid size, bullet over MAXBULLET (derives from lint constant)
{ printf '# T\n'; printf -- '- %s\n' "$(head -c $((MAXBULLET + 50)) /dev/zero | tr '\0' 'x')"; } > "$FIX/longbullet.md"
check longbullet 1 "$FIX/longbullet.md"

# 3. pointer target missing
{ printf '## Sec\n'; printf '> 详细: `~/missing-target.md`\n'; } > "$FIX/badtarget.md"
check badtarget 1 "$FIX/badtarget.md"

# 4. section without pointer
{ printf '## Sec\n'; printf 'body text\n'; } > "$FIX/nopointer.md"
check nopointer 1 "$FIX/nopointer.md"

# 5. clean
: > "$FIX/target.md"
{ printf '# T\n'; printf '## Sec\n'; printf '> 详细: `~/target.md`\n'; printf -- '- short bullet\n'; } > "$FIX/clean.md"
check clean 0 "$FIX/clean.md"

# 6. prefixed pointer (评审循环详细) with missing target — wide match must validate it
: > "$FIX/ok.md"
{ printf '## S\n'; printf '> 详细: `~/ok.md`\n'; printf '> 评审循环详细: `~/gone.md`\n'; } > "$FIX/prefix-missing.md"
check prefixed-pointer-missing-target 1 "$FIX/prefix-missing.md"

# 7. stale self-description — line names agents-md-lint but caps fail to extract/match
{ printf '# T\n'; printf '## Sec\n'; printf '> 详细: `~/target.md`\n'; printf -- '- short bullet\n'; printf -- '- 硬门槛：单条 ≤120 字节、全文件 ≤5KB，`agents-md-lint` 校验\n'; } > "$FIX/stale-self.md"
check stale-self-description 1 "$FIX/stale-self.md"

# 8. multiple pointers, all valid (regression stub)
: > "$FIX/ok2.md"
{ printf '## S\n'; printf '> 详细: `~/ok.md`\n'; printf '> 评审循环详细: `~/ok2.md`\n'; } > "$FIX/multi-valid.md"
check multi-pointer-valid 0 "$FIX/multi-valid.md"

# --- target-resolution cases: no-arg pick + explicit-arg priority -------------------
# Every fixture lives under $FIX with controlled HOME ($MDIR); the real ~/.dotfiles is never read.
RC=0
OUT=
run_lint() { # <home> <cwd> [args...] -> sets RC + OUT (lint stdout+stderr)
  local home=$1 cwd=$2
  shift 2
  RC=0
  OUT=$(cd "$cwd" && HOME="$home" "$LINT" "$@" 2>&1) || RC=$?
}

expect_case() { # <name> <want_rc> <want_last_line>
  local name=$1 want=$2 wantline=$3 last
  last=$(printf '%s\n' "$OUT" | tail -n 1)
  total=$((total + 1))
  if [ "$RC" -eq "$want" ] && [ "$last" = "$wantline" ]; then
    echo "PASS $name (exit $RC, last: $last)"
  else
    echo "FAIL $name: want exit $want + last '$wantline', got exit $RC + last '$last'"
    printf '%s\n' "$OUT" | sed 's/^/    | /'
    fails=$((fails + 1))
  fi
}

MDIR=$FIX/home # controlled HOME; its .dotfiles default stands in for the main repo
mkdir -p "$MDIR/.dotfiles/.agent"
: > "$MDIR/tgt.md" # pointer target shared by all clean fixtures below
MDEF=$MDIR/.dotfiles/.agent/AGENTS.global.md
write_clean() { printf '# T\n## Sec\n> 详细: `~/tgt.md`\n- short bullet\n' > "$1"; }
write_dirty() { write_clean "$1"; printf -- '- %s\n' "$(head -c $((MAXBULLET + 50)) /dev/zero | tr '\0' 'x')" >> "$1"; }

WT=$FIX/wt # git repo fixture standing in for an agora worktree
mkdir -p "$WT/.agent" "$WT/sub"
git -C "$WT" init -q
WTAG=$WT/.agent/AGENTS.global.md

# A false-green guard: clean HOME default + dirty worktree file; no-arg run in the worktree
#   root must FAIL on the worktree file (old impl silently linted the clean HOME default).
write_clean "$MDEF"; write_dirty "$WTAG"
run_lint "$MDIR" "$WT"
expect_case 'A noarg-worktree-dirty' 1 "agents-md-lint: checked $WTAG"

# B false-red guard (ag-df192c shape): dirty HOME default + clean worktree file; no-arg run
#   in the worktree root must PASS on the worktree file.
write_dirty "$MDEF"; write_clean "$WTAG"
run_lint "$MDIR" "$WT"
expect_case 'B noarg-worktree-clean' 0 "agents-md-lint: checked $WTAG"

# C from a worktree subdirectory the root file is still the target (HOME default stays dirty)
run_lint "$MDIR" "$WT/sub"
expect_case 'C noarg-worktree-subdir' 0 "agents-md-lint: checked $WTAG"

# D non-git cwd falls back to the HOME default file
NG=$FIX/nogit
mkdir -p "$NG"
run_lint "$MDIR" "$NG"
expect_case 'D noarg-nongit-home-fallback' 1 "agents-md-lint: checked $MDEF"

# E git repo without .agent/AGENTS.global.md falls back to the HOME default file
GA=$FIX/git-noagent
mkdir -p "$GA"
git -C "$GA" init -q
run_lint "$MDIR" "$GA"
expect_case 'E noarg-git-without-agent-home-fallback' 1 "agents-md-lint: checked $MDEF"

# F explicit arg wins over both the clean git-root file and the dirty HOME default
write_clean "$WTAG"; write_dirty "$MDEF"
write_dirty "$WT/bad.md"; write_clean "$WT/good.md"
run_lint "$MDIR" "$WT" "$WT/bad.md"
expect_case 'F1 explicit-arg-bad-wins' 1 "agents-md-lint: checked $WT/bad.md"
run_lint "$MDIR" "$WT" good.md
expect_case 'F2 explicit-arg-good-wins-relative' 0 "agents-md-lint: checked good.md"

# G explicit arg with unset HOME runs to completion (regression guard: v2 once dereferenced
#   $HOME before the arg check under set -u; pointer-less file needs no HOME).
printf '# T\n- short bullet\n' > "$WT/plain.md"
RC=0
OUT=$(env -u HOME "$LINT" "$WT/plain.md" 2>&1) || RC=$?
expect_case 'G unset-home-explicit-arg' 0 "agents-md-lint: checked $WT/plain.md"

# H dash-leading filename is linted as a file, not parsed as options (guards the grep -- fix;
#   busybox awk takes it as a plain filename — do NOT add `--` to awk calls, busybox would
#   open the literal file "--" and false-green the bullet check).
write_dirty "$WT/-bad.md"
run_lint "$MDIR" "$WT" -bad.md
expect_case 'H dash-leading-arg-dirty' 1 "agents-md-lint: checked -bad.md"

# count-consistency fixtures (registry: principles.md:Decisions; 2026-11-13)
touch "$FIX/nothing.md"
cfix=$FIX/croot; mkdir -p "$cfix/.agent" "$cfix/docs/agents/knowledge/modules"
printf '# AGENTS\n\n## 行为准则\n> 详细: `~/nothing.md`\n- a\n' > "$cfix/.agent/AGENTS.global.md"
printf '# p\n\n全局 agent 的 2 条核心行为原则\n\n## Decisions\n\n### A (2026-11-13)\n- x\n### B (2026-11-13)\n- y\n' > "$cfix/docs/agents/knowledge/modules/principles.md"
check "count-consistency ok" 0 "$cfix/.agent/AGENTS.global.md"
printf '# p\n\n全局 agent 的 3 条核心行为原则\n\n## Decisions\n\n### A (2026-11-13)\n- x\n### B (2026-11-13)\n- y\n' > "$cfix/docs/agents/knowledge/modules/principles.md"
check "count-consistency self mismatch" 1 "$cfix/.agent/AGENTS.global.md"
printf '# p\n\n全局 agent 的 2 条核心行为原则\n\n## Decisions\n\n### A (2026-11-13)\n- x\n### B (2026-11-13)\n- y\n' > "$cfix/docs/agents/knowledge/modules/principles.md"
printf '| principles | 全局 agent 5 条核心行为原则 | x |\n' > "$cfix/docs/agents/knowledge/knowledge-index.md"
check "count-consistency index mismatch" 1 "$cfix/.agent/AGENTS.global.md"

if [ "$fails" -gt 0 ]; then
  echo "agents-md-lint-selftest: $fails case(s) FAILED"
  exit 1
fi
echo "agents-md-lint-selftest: all $total cases passed"
