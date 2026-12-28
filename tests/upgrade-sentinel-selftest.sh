#!/usr/bin/env bash
# upgrade-sentinel-selftest.sh — upgrade-sentinel 插件＋upgrade-regression 聚合脚本自检
# 断言：A1 一致静默／A2 不一致恰一次提醒含脚本路径／A3 无指纹静默且插件不写／A4 造红汇总＋指纹
# 不更新（版本已变仍不写）／A5 全绿指纹更新／A6 glob 纳入新增 selftest／A7 全量回归绿（仅独立
# 直跑时执行，聚合上下文 ACTIVE=1 免递归）；附：opencode 不可达 fail-open、UPGRADE_SENTINEL_OFF 惰性。
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLUGIN="$ROOT/upgrade-sentinel/upgrade-sentinel.ts"
REGRESSION="$ROOT/tests/upgrade-regression.sh"
command -v bun >/dev/null 2>&1 || {
    echo "upgrade-sentinel-selftest: bun unavailable, abort"; exit 127
}
BUN="$(command -v bun)"
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/upgrade-sentinel-selftest.XXXXXX")"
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

mkdir -p "$SCRATCH/bin" "$SCRATCH/home"
printf '#!/usr/bin/env bash\ncat "$(dirname "$0")/version"\n' >"$SCRATCH/bin/opencode"
chmod +x "$SCRATCH/bin/opencode" # 版本桩：echo $SCRATCH/bin/version
echo "9.9.9" >"$SCRATCH/bin/version"

cat >"$SCRATCH/driver.ts" <<EOF
const prompts: any[] = [];
const ctx: any = {
  session: { prompt: async (p: any) => { prompts.push(p); } },
  event: {
    subscribe: () => (async function* () {
      yield { type: "session.execution.started", data: { sessionID: "ses_a" } };
      yield { type: "session.idle", data: { sessionID: "ses_a" } }; // 同会话第二事件：验证一次性
      await new Promise((r) => setTimeout(r, 400));
    })(),
  },
};
const m = await import("$PLUGIN");
m.default.setup(ctx);
await new Promise((r) => setTimeout(r, 700));
console.log(JSON.stringify(prompts));
EOF

run_driver() { env PATH="$SCRATCH/bin:$PATH" UPGRADE_SENTINEL_HOME="$SCRATCH/home" "$@" "$BUN" run "$SCRATCH/driver.ts" 2>&1 | tail -1; }
# A1 版本一致 → 静默
printf '9.9.9\n' >"$SCRATCH/home/last-ok-version"
out="$(run_driver)"
[ "$out" = "[]" ] && ok "A1 版本一致静默" || bad "A1 应静默: $out"
# A2 版本不一致 → 恰一次提醒且含回归脚本路径（同会话第二事件不重复）
printf '0.0.1\n' >"$SCRATCH/home/last-ok-version"
out="$(run_driver)"
if [[ "$out" == *"tests/upgrade-regression.sh"* ]] && [ "$(grep -o '"sessionID"' <<<"$out" | wc -l)" -eq 1 ]; then
    ok "A2 不一致一次性提醒含脚本路径"
else
    bad "A2 提醒缺失/重复/缺路径: $out"
fi
# 附1 opencode 不可达 → fail-open 静默（env -i 无 PATH，指纹不一致本应提醒）
out="$(env -i HOME="$HOME" UPGRADE_SENTINEL_HOME="$SCRATCH/home" "$BUN" run "$SCRATCH/driver.ts" 2>&1 | tail -1)"
[ "$out" = "[]" ] && ok "附1 opencode 不可达 fail-open 静默" || bad "附1 未静默: $out"

# 附2 kill switch → 惰性（指纹仍不一致）
out="$(run_driver UPGRADE_SENTINEL_OFF=1)"
[ "$out" = "[]" ] && ok "附2 UPGRADE_SENTINEL_OFF=1 惰性" || bad "附2 未静默: $out"
# A3 无指纹（首次）→ 静默且插件不写指纹
rm -f "$SCRATCH/home/last-ok-version"
out="$(run_driver)"
if [ "$out" = "[]" ] && [ ! -e "$SCRATCH/home/last-ok-version" ]; then
    ok "A3 无指纹静默且插件不写"
else
    bad "A3: out=$out 写了指纹=$([ -e "$SCRATCH/home/last-ok-version" ] && echo yes || echo no)"
fi
# —— 聚合脚本：隔离仓树（拷贝 regression＋fake selftests，指纹落隔离 home，版本桩可控）——
AG="$SCRATCH/ag"
STUB2="$SCRATCH/agbin"
mkdir -p "$AG/tests" "$STUB2" "$AG/home"
cp "$REGRESSION" "$AG/tests/"
printf '#!/usr/bin/env bash\ncat "$(dirname "$0")/version"\n' >"$STUB2/opencode"
chmod +x "$STUB2/opencode"
echo "1.0.0" >"$STUB2/version"
run_ag() { (cd "$AG" && env PATH="$STUB2:$PATH" UPGRADE_SENTINEL_HOME="$AG/home" bash tests/upgrade-regression.sh 2>&1); }
fp() { cat "$AG/home/last-ok-version" 2>/dev/null; }
echo 'exit 0' >"$AG/tests/fake-green-selftest.sh"
# A5 全绿 → 指纹更新
out="$(run_ag)"
rc=$?
[ "$rc" -eq 0 ] && [ "$(fp)" = "1.0.0" ] && ok "A5 全绿指纹更新" || bad "A5: rc=$rc fp=$(fp) out=$out"
# A4 造红（并模拟升级：桩版本 1.0.0→2.0.0）→ 汇总失败＋指纹不更新
echo 'echo boom >&2; exit 1' >"$AG/tests/fake-red-selftest.sh"
echo "2.0.0" >"$STUB2/version"
out="$(run_ag)"
rc=$?
if [ "$rc" -ne 0 ] && [[ "$out" == *"FAIL"*"fake-red-selftest.sh"* ]] && [ "$(fp)" = "1.0.0" ]; then
    ok "A4 造红汇总失败且指纹不更新（版本已变仍 1.0.0）"
else
    bad "A4: rc=$rc fp=$(fp) out=$out"
fi
# A6 glob 聚合自动纳入新增 selftest
echo 'exit 0' >"$AG/tests/fake-new-selftest.sh"
out="$(run_ag)"
[[ "$out" == *"PASS tests/fake-new-selftest.sh"* ]] && ok "A6 glob 纳入新增 selftest" || bad "A6 未纳入: $out"
# A7 既有 selftest 回归全绿（独立直跑时；聚合上下文 ACTIVE=1 免递归——外层聚合即 A7 本体）
if [ "${UPGRADE_REGRESSION_ACTIVE:-}" = "1" ]; then
    echo "skip: A7（聚合上下文 ACTIVE=1，外层聚合即覆盖）"
elif bash "$REGRESSION" >/dev/null 2>&1; then
    ok "A7 既有 selftest 回归全绿"
else
    bad "A7 聚合回归非零"
fi
echo "----------------------------------------"
echo "pass=$PASS fail=$FAIL"
[ "$FAIL" -eq 0 ]
