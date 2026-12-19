#!/usr/bin/env bash
# ocr-lint-rules-selftest.sh — OCR 全局评审规则自检（形态照抄 ocr-queue-gate-selftest：set -u、ok/bad、passed=N failed=M、FAIL 非零退出）
# 断言：rule.json 解析＋schema（3 条、path/rule 非空串、merge_system_rule 全 true、种子 path 集合钉死、path 去重）；
# ocr 在位时实弹探针：--rule 指向 rule.json——匹配文件（install.sh）报 Custom 且种子文案回显（Rule 非空），
# 不匹配文件（README.zh-CN.md）落 System built-in；ocr 不在 PATH 则探针 skip 不红。
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
RULE="$ROOT/ocr-lint-rules/rule.json"
[ -f "$RULE" ] || { echo "FAIL: missing $RULE"; exit 1; }
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "ok: $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL: $1"; }

echo "--- rule.json 解析＋schema＋去重 ---"
SEED=""
command -v python3 >/dev/null || { echo "ocr-lint-rules-selftest: python3 unavailable, abort"; exit 127; } # 唯一 JSON 校验器缺件即 abort，不空跑绿（照 ocr-queue-gate-selftest bun 先例）
OUT="$(python3 -c '
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8-sig"))
rs = d.get("rules")
assert isinstance(rs, list) and len(rs) == 3, f"rules 须为 3 条 list: {len(rs) if isinstance(rs, list) else type(rs).__name__}"
want = {"**/*.{sh,bash}", "**/*.py", "**/*.{ts,mts,cts}"}
paths = []
for r in rs:
    assert isinstance(r.get("path"), str) and r["path"], f"path 非空串: {r!r}"
    assert isinstance(r.get("rule"), str) and r["rule"], f"rule 非空串: {r!r}"
    assert r.get("merge_system_rule") is True, f"merge_system_rule 须 true: {r!r}"
    paths.append(r["path"])
assert set(paths) == want, f"种子 path 集合漂移: {paths}"
assert len(paths) == len(set(paths)), f"path 去重失败: {paths}"
print(next(r["rule"] for r in rs if r["path"] == "**/*.{sh,bash}")[:10])
' "$RULE" 2>&1)"; rc=$?
if [ "$rc" -eq 0 ]; then
  SEED="$OUT" # 成功时 stderr 恒空、stdout 恰一行＝shell 种子规则片段
  ok "解析＋schema（3 条、非空、merge_system_rule 全 true、种子 path 钉死、path 去重）"
else
  bad "解析＋schema: $OUT"
fi

echo "--- ocr 实弹探针（--rule 自定义层）---"
if command -v ocr >/dev/null 2>&1 && [ -n "$SEED" ]; then
  out="$(cd "$ROOT" && ocr rules check --rule "$RULE" install.sh 2>&1)" # stderr 一并入 out：失败时诊断可见（含 ocr 版本提示噪音，不影响 grep）
  if printf '%s\n' "$out" | grep -q "Source: Custom" && printf '%s\n' "$out" | grep -qF "$SEED"; then
    ok "命中探针：install.sh 报 Custom 且种子文案回显（Rule 非空＋系统规则叠加）"
  else
    bad "命中探针失败: $(printf '%s' "$out" | head -3)"
  fi
  out2="$(cd "$ROOT" && ocr rules check --rule "$RULE" README.zh-CN.md 2>&1)"
  if printf '%s\n' "$out2" | grep -q "Source: System built-in"; then
    ok "不命中探针：README.zh-CN.md 落 System built-in（规则不覆盖非代码路径）"
  else
    bad "不命中探针失败: $(printf '%s' "$out2" | head -3)"
  fi
else
  echo "skip: ocr 实弹探针（ocr 不在 PATH 或 schema 未跑）"
fi

echo "passed=$PASS failed=$FAIL"
[ "$FAIL" -eq 0 ]
