#!/usr/bin/env bash
# git-guard-core-isolation-selftest.sh — git-guard L2 core 隔离双查（ag-6b2cc04d A1 e2e，
# 分层判据预审 F2/F6 机械可查）：①core/*.ts 无 opencode import；②core/*.ts 无
# ctx／session.get／event.subscribe／setTimeout 标识符；③import 全为 node: 内建
# （L2 仅 node 内建）；④core／adapter 落位哨（拆层形态在位）。
# sid→目录解析与定时器调度属 L3 adapter（git-guard/adapters/opencode/git-guard.ts），
# 本断言钉住「core 纯逻辑、可跨 harness（pi/dsh）与 issue-agent 引用」的层界不漂移。
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CORE="$ROOT/git-guard/core"
ADAPTER="$ROOT/git-guard/adapters/opencode/git-guard.ts"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "ok: $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL: $1"; }

if [ -s "$ADAPTER" ]; then ok "④ adapter 在位（L3 钩子翻译层落点）"; else bad "④ adapter 缺席: $ADAPTER"; fi
if ls "$CORE"/*.ts >/dev/null 2>&1; then ok "④ core 在位（L2 纯逻辑层落点）"; else echo "FAIL: core/ 无 .ts——L2 层缺席"; exit 1; fi

h1="$(grep -nE '(from|require[[:space:]]*\(|import)[[:space:]]*["'\'']opencode' "$CORE"/*.ts 2>/dev/null || true)"
if [ -z "$h1" ]; then ok "① core 无 opencode import"; else bad "① opencode import 命中: $h1"; fi

h2="$(grep -nE '\bctx\b|session\.get|event\.subscribe|setTimeout' "$CORE"/*.ts 2>/dev/null || true)"
if [ -z "$h2" ]; then ok "② core 无 ctx/session.get/event.subscribe/setTimeout 标识符（双查之二）"; else bad "② 标识符命中: $h2"; fi

h3="$(grep -nE '^import[[:space:]].*from[[:space:]]*["'\'']' "$CORE"/*.ts 2>/dev/null | grep -v 'from "node:' || true)"
if [ -z "$h3" ]; then ok "③ core import 全为 node: 内建"; else bad "③ 非 node: import: $h3"; fi

echo "----------------------------------------"
[ "$FAIL" -eq 0 ] && echo "all $PASS cases passed" || { echo "pass=$PASS fail=$FAIL"; exit 1; }
