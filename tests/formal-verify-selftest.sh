#!/usr/bin/env bash
# formal-verify-selftest.sh — formal-verify.sh 路由/判定/退出码自检（模式照抄 wt-new/syntax-check selftest：
# set -u、ok/bad 计数、trap 清场、FAIL>0 退出非零）。stub esbmc/crosshair 注入 PATH 前列，
# STUB_MODE 驱动四形态（SUCCESSFUL/FAILED/无裁定行 rc3/sleep 30），stub 记录调用参数进 FV_LOG 供断言。
# 断言：①.c/.cpp/.cc/.cxx 走 esbmc 臂且参数含 --timeout 120、无 --unwinding-assertions ②.py 双臂均被调（esbmc＋crosshair）
#       ③.sh/.ts/.mts/.cts/.md→SKIP ④SUCCESSFUL→PASS rc0 ⑤FAILED→FAIL rc1 ⑥无裁定 rc3→工具错 FAIL rc1
#       ⑦FV_TIMEOUT=1+slow→超时 FAIL rc1 ⑧不存在文件→SKIP rc0 ⑨stub 输出 no checkable functions rc0→SKIP rc0
#       ⑩缺工具（PATH 剥 stub 目录）→SKIP+提示 rc0 ⑪无参数→rc64 ⑫py 双臂双 PASS（esbmc 带版本、措辞按臂不混用）
#       ⑬py FAIL 臂 ⑭py 双臂超时→SKIP 未完成 rc0（不阻断）
#       ⑮esbmc 内部到期（Timed out 无裁定行）→超时 FAIL 不落工具错臂
#       ⑰flock 锁文件建于 XDG_CACHE_HOME ⑱缺 flock fail-open 直跑 ⑲SKIP 不建锁不排队 ⑳建目录失败 fail-open ㉑互斥排队实锚 ㉒㉓rc137 两臂分类
#       ㉔py unwinding 断言违例→SKIP 未完成 rc0 ㉕㉖esbmc 转换失败 rc4/裸 rc6→SKIP 工具域缺口 rc0
#       ㉗unwinding 子串回显伪造（SPOOFUW：真 assertion 类别在场）→FAIL 不降级 rc1 ㉘零 VCC→SKIP 防假 PASS ㉙rc125→FAIL 配置错 ㉚crosshair 无法加载→SKIP 不冒充反例
#       ㉟㊱㊲内存闸旋钮：≥13 位溢出落回缺省/18000 直通与 XH 接线正向钉（stub 记 /proc/self/limits 取证）
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FV="$ROOT/formal-verify/opencode/formal-verify.sh"
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/formal-verify-selftest.XXXXXX")"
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

STUB="$SCRATCH/bin"
mkdir -p "$STUB"
FV_LOG="$SCRATCH/calls.log"
: >"$FV_LOG"
export FV_LOG
cat >"$STUB/esbmc" <<'EOF'
#!/usr/bin/env bash
echo "esbmc $*" >> "$FV_LOG"
grep -i "max address space" /proc/self/limits | tr -s " " >> "$FV_LOG" # 内存闸取证：stub 是 prlimit 后代，self limits＝实际施限值（prlimit 真二进制不入 argv 日志）
case "${STUB_MODE:-}" in
  SUCCESSFUL) echo "VERIFICATION SUCCESSFUL"; echo "ESBMC version 8.9.0 64-bit x86_64 linux" ;; # 版本行＝py 臂提取断言料（C 臂不提取，文案零变化）
  FAILED)     for i in $(seq 1 30); do echo "filler-$i"; done; echo "VERIFICATION FAILED" ;;
  NORC3)      echo "esbmc internal trace line1"; for i in $(seq 2 30); do echo "fillerN-$i"; done; exit 3 ;;
  TIMEDOUT)   echo "ERROR: Timed out" ;; # rc=0 但输出含 Timed out→须判超时而非工具错（esbmc 内部到期形态）
  UNWIND)     printf '  FAILED       [f.unwinding.1]  line 3  unwinding assertion s1\n'; echo "VERIFICATION FAILED" ;; # 合成形态钉全 unwinding 类别腿（真机 8.9.0 未观测到：真形态=assertion 类别＋消息含 unwinding assertion 字样→SPOOFUW，生产无 --unwind 落超时腿）
  SPOOFUW)    printf 't.py:2: assertion x > 0: unwinding assertion\ninjected FAILED [g.unwinding.2]\n  FAILED       [f.assertion.1]  line 2  assertion x > 0\n'; echo "VERIFICATION FAILED" ;; # 回显伪造子串＋假 unwinding 行，真 assertion 类别在场→须 FAIL 不降级
  CONV4)      echo "CONVERSION ERROR: open() not in modeled whitelist"; exit 4 ;;
  CONV6)      echo "ERROR: untyped receiver chain"; exit 6 ;; # 裸 rc6 无文本：钉 rc 判据腿
  NOVCC)      echo "Generated 0 VCC(s), 0 remaining after simplification (0 assignments)"; echo "VERIFICATION SUCCESSFUL"; echo "ESBMC version 8.9.0 64-bit x86_64 linux" ;; # 零性质 SUCCESSFUL＝vacuous PASS 须 SKIP（B-R2 F1）
  T125)       echo "timeout: invalid time interval 'abc'"; exit 125 ;; # FV_TIMEOUT 非法值＝配置错 FAIL fail-closed（B-R2 F2）
  SPOOF)      printf 'spoof.c:1:20: error: assertion 0 == 1 && "VERIFICATION SUCCESSFUL" failed\nFAILED [main.assertion.1] assertion 0 == 1 && "VERIFICATION SUCCESSFUL"\n'; exit 1 ;; # 裁定串经回显内联注入（非独占整行）→须不得 PASS
  SLOW)       sleep 30 ;;
  K137)       exit 137 ;; # 直退 137 钉 KILL 路分类（免等 timeout -k 宽限）
esac
exit 0
EOF
cat >"$STUB/crosshair" <<'EOF'
#!/usr/bin/env bash
echo "crosshair $*" >> "$FV_LOG"
grep -i "max address space" /proc/self/limits | tr -s " " >> "$FV_LOG" # 同上（XH 旋钮取证）
case "${STUB_MODE:-}" in
  NOCHECK) echo "WARNING: Targets found, but contain no checkable functions."; exit 0 ;;
  FAILED)  echo "t.py:4: error: false when calling f(0) (which returns 1)"; exit 1 ;;
  SLOW)    sleep 30 ;;
  K137)    exit 137 ;; # 同上（py 臂归超时）
  IMPFAIL) echo "Could not import your code:"; echo "Traceback (most recent call last):"; echo "FileNotFoundError: [Errno 2] No such file or directory: '/tmp/x'"; exit 1 ;; # 模块加载即崩＝无可检证据 SKIP 不冒充反例（verify A4）
esac
exit 0
EOF
chmod +x "$STUB/esbmc" "$STUB/crosshair"

C="$SCRATCH/a.c"
printf 'int main(void) { return 0; }\n' >"$C"
CPP="$SCRATCH/b.cpp"
printf 'int main() { return 0; }\n' >"$CPP"
CCF="$SCRATCH/b.cc"
printf 'int main() { return 0; }\n' >"$CCF"
CXXF="$SCRATCH/b.cxx"
printf 'int main() { return 0; }\n' >"$CXXF"
PY="$SCRATCH/t.py"
printf 'def f(x):\n    return x\n' >"$PY"
SH="$SCRATCH/x.sh"
printf '#!/bin/sh\ntrue\n' >"$SH"
TS="$SCRATCH/x.ts"
printf 'const x = 1\n' >"$TS"
MTS="$SCRATCH/x.mts"
printf 'const x: number = 1\n' >"$MTS"
CTS="$SCRATCH/x.cts"
printf 'const x: number = 1\n' >"$CTS"
MD="$SCRATCH/x.md"
printf '# x\n' >"$MD"
GHOST="$SCRATCH/ghost.c" # ⑧ 恒不存在（不创建）

run_fv() { (cd "$SCRATCH" && PATH="$STUB:$PATH" XDG_CACHE_HOME="$SCRATCH/cache" STUB_MODE="$1" bash "$FV" "${@:2}"); } # cd 进 SCRATCH：FAIL 落盘写 $SCRATCH/.review-loop 随 trap 清场不污调用方 cwd；XDG 指 SCRATCH 锁文件不落真实 ~/.cache，并发跑自检互不锁

# ① .c/.cpp/.cc/.cxx 走 esbmc 臂、参数含 --timeout 120（FV_TIMEOUT 置空钉缺省）、无 --unwinding-assertions（stub 调用日志取证）
: >"$FV_LOG"
export FV_TIMEOUT='' # 置空导出→脚本 :- 回落缺省 120（钉缺省断言，兼抗外层环境 FV_TIMEOUT 泄漏）
out="$(run_fv SUCCESSFUL "$C" "$CPP" "$CCF" "$CXXF")"
rc=$?
unset FV_TIMEOUT # 还原环境，防外溢后续断言
if [ "$rc" -eq 0 ] &&
    [ "$(grep -cE "esbmc .*(a\.c|b\.cpp|b\.cc|b\.cxx) --timeout 120" "$FV_LOG")" -eq 4 ] &&
    ! grep -q "unwinding-assertions" "$FV_LOG"; then
    ok "① C/C++ 四扩展名全走 esbmc 臂且参数含 --timeout 120、无 --unwinding-assertions"
else
    bad "① esbmc 臂/参数异常: rc=$rc log=[$(cat "$FV_LOG")]"
fi

# ② .py 走 crosshair 臂
: >"$FV_LOG"
out="$(run_fv NOCHECK "$PY")"
rc=$?
if [ "$rc" -eq 0 ] && grep -q "crosshair check $PY" "$FV_LOG" && grep -q "esbmc $PY" "$FV_LOG"; then
    ok "② .py 双臂均被调（log: $(cat "$FV_LOG")）"
else
    bad "② py 双臂异常: rc=$rc log=[$(cat "$FV_LOG")]"
fi

# ③ .sh/.ts/.mts/.cts/.md→SKIP（零工具调用）
: >"$FV_LOG"
out="$(run_fv SUCCESSFUL "$SH" "$TS" "$MTS" "$CTS" "$MD")"
rc=$?
if [ "$rc" -eq 0 ] &&
    [ "$(printf '%s\n' "$out" | grep -c '^SKIP:')" -eq 5 ] &&
    [ ! -s "$FV_LOG" ]; then
    ok "③ .sh/.ts/.mts/.cts/.md→SKIP×5 且零工具调用（rc0）"
else
    bad "③ SKIP 臂异常: rc=$rc skip_lines=$(printf '%s\n' "$out" | grep -c '^SKIP:') log=[$(cat "$FV_LOG")]"
fi

# ④ SUCCESSFUL→PASS rc0
out="$(run_fv SUCCESSFUL "$C")"
rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q "^PASS: $C"; then
    ok "④ SUCCESSFUL→PASS rc0"
else
    bad "④ PASS 臂异常: rc=$rc out=[$out]"
fi

# ⑤ FAILED→FAIL rc1（附输出尾 25 行：30 行 filler 钉切片方向——须含尾行裁定与 filler-30、不含 filler-1）
out="$(run_fv FAILED "$C")"
rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -q "^FAIL: $C" &&
    printf '%s\n' "$out" | grep -q "VERIFICATION FAILED" && printf '%s\n' "$out" | grep -q "filler-30" &&
    ! printf '%s\n' "$out" | grep -q "filler-1\$"; then
    ok "⑤ FAILED→FAIL rc1 附尾 25 行（filler 钉尾切片：filler-30 在、filler-1 剪掉）"
else
    bad "⑤ FAILED 臂异常: rc=$rc out=[$out]"
fi

# ⑥ 无裁定行 rc3→工具错 FAIL rc1（附输出头 10 行：首行在、fillerN-30 剪掉）
out="$(run_fv NORC3 "$C")"
rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -q "工具错误（rc=3" && printf '%s\n' "$out" | grep -q "internal trace line1" &&
    ! printf '%s\n' "$out" | grep -q "fillerN-30" && ! printf '%s\n' "$out" | grep -q "超时"; then
    ok "⑥ 无裁定 rc3→工具错 FAIL rc1（filler 钉头切片：首行在、fillerN-30 剪掉，未按超时冒认）"
else
    bad "⑥ 工具错臂异常: rc=$rc out=[$out]"
fi

# ⑦ FV_TIMEOUT=1 + slow→超时 FAIL rc1（coreutils timeout 124 短路）
out="$(FV_TIMEOUT=1 run_fv SLOW "$C")"
rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -q "超时"; then
    ok "⑦ FV_TIMEOUT=1+slow→超时 FAIL rc1（超时≠不安全已注明）"
else
    bad "⑦ 超时臂异常: rc=$rc out=[$out]"
fi

# ⑫ py 双臂双 PASS：esbmc 臂判定行带版本＋「有界数学证明（验证界内）」、crosshair 臂「策略预算内未找到反例」（整行锚定＝措辞按臂）
out="$(run_fv SUCCESSFUL "$PY")"
rc=$?
if [ "$rc" -eq 0 ] &&
    printf '%s\n' "$out" | grep -q "^PASS: $PY — esbmc(8.9.0) 有界数学证明（验证界内）" &&
    printf '%s\n' "$out" | grep -q "^PASS: $PY — crosshair 策略预算内未找到反例"; then
    ok "⑫ py 双臂双 PASS：esbmc 带版本标识、措辞按臂"
else
    bad "⑫ py 双 PASS 臂异常: rc=$rc out=[$out]"
fi

# ⑬ py FAIL 臂（非零 rc→FAIL 附尾 25 行，反例行在输出内）
out="$(run_fv FAILED "$PY")"
rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -q "^FAIL: $PY" && printf '%s\n' "$out" | grep -q "false when calling"; then
    ok "⑬ py 双臂 FAILED→FAIL rc1 且反例行附输出"
else
    bad "⑬ py FAIL 臂异常: rc=$rc out=[$out]"
fi

# ⑭ py 双臂超时→双双 SKIP 未完成 rc0（同超时口径不阻断，不冒充反例）
out="$(FV_TIMEOUT=1 run_fv SLOW "$PY")"
rc=$?
if [ "$rc" -eq 0 ] && [ "$(printf '%s\n' "$out" | grep -c '验证未完成')" -eq 2 ] && ! printf '%s\n' "$out" | grep -q "^FAIL:"; then
    ok "⑭ py 双臂超时→SKIP 未完成×2 rc0"
else
    bad "⑭ py 超时臂异常: rc=$rc out=[$out]"
fi

# ⑮ esbmc 内部到期（rc=0 但输出含 Timed out、无裁定行→须判超时而非工具错）
out="$(run_fv TIMEDOUT "$C")"
rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -q "超时" && ! printf '%s\n' "$out" | grep -q "工具错误"; then
    ok "⑮ esbmc 内部到期形态→超时 FAIL rc1（不落工具错臂）"
else
    bad "⑮ 内部到期臂异常: rc=$rc out=[$out]"
fi

# ⑯ 裁定串回显注入（内联非独占整行）不得 PASS——独占整行锚定＋FAIL 前置 fail-closed
out="$(run_fv SPOOF "$C")"
rc=$?
if [ "$rc" -eq 1 ] && ! printf '%s\n' "$out" | grep -q "^PASS:" && printf '%s\n' "$out" | grep -q "^FAIL: $C"; then
    ok "⑯ 裁定串内联注入→FAIL rc1 不假 PASS（整行锚定生效）"
else
    bad "⑯ 注入臂异常: rc=$rc out=[$out]"
fi

# ⑰ flock 排队正路（真臂经 run_locked）→锁文件建于 XDG_CACHE_HOME 且 PASS rc0（run_fv 已钉 XDG，勿再前缀——前缀在函数调用后泄漏进测试 shell）
out="$(run_fv SUCCESSFUL "$C")"
rc=$?
if [ "$rc" -eq 0 ] && [ -f "$SCRATCH/cache/formal-verify.lock" ]; then
    ok "⑰ 真臂经 flock 排队：锁文件建于 XDG_CACHE_HOME（守卫/flock 参数回归锚）"
else
    bad "⑰ flock 正路异常: rc=$rc lock=$([ -f "$SCRATCH/cache/formal-verify.lock" ] && echo yes || echo no)"
fi

# ⑱ 缺 flock→fail-open 直跑（REALBIN 系 PATH 无 flock＋stub esbmc 在场）→stub 被调 PASS rc0
FB="$SCRATCH/failopen-bin"
mkdir -p "$FB"
for t in bash grep tail head timeout mkdir sleep; do ln -s "$(command -v "$t")" "$FB/$t"; done
cp "$STUB/esbmc" "$FB/esbmc"
: >"$FV_LOG"
out="$(PATH="$FB" STUB_MODE=SUCCESSFUL XDG_CACHE_HOME="$SCRATCH/cache-fo" bash "$FV" "$C")"
rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q "^PASS: $C" && grep -q "esbmc" "$FV_LOG" && [ ! -e "$SCRATCH/cache-fo" ]; then
    ok "⑱ 缺 flock→fail-open 直跑（stub 被调 PASS rc0 且从未碰缓存目录＝守卫在 flock 腿短路）"
else
    bad "⑱ fail-open 臂异常: rc=$rc out=[$out] log=[$(cat "$FV_LOG")]"
fi

# ⑲ SKIP 路径不建锁不排队（扩展名不路由→连缓存目录都不建；直呼脚本——run_fv 会重钉 XDG 使本例恒真）
out="$(PATH="$STUB:$PATH" STUB_MODE=SUCCESSFUL XDG_CACHE_HOME="$SCRATCH/cache-skip" bash "$FV" "$MD")"
rc=$?
if [ "$rc" -eq 0 ] && [ ! -e "$SCRATCH/cache-skip" ]; then
    ok "⑲ SKIP 不建锁不排队（无锁文件无缓存目录）"
else
    bad "⑲ SKIP 建锁异常: rc=$rc exists=$([ -e "$SCRATCH/cache-skip" ] && echo yes || echo no)"
fi

# ⑳ 建目录失败（XDG 父为普通文件 ENOTDIR，root/非 root 一致）→fail-open 直跑 PASS rc0
# （独立 bin 带 flock——守卫须越过 flock 腿才被 mkdir 腿拦，复用 ⑱ 的无 flock bin 会恒真）
: >"$SCRATCH/notadir"
FBD="$SCRATCH/fv-bin-flock"
mkdir -p "$FBD"
for t in bash grep tail head timeout mkdir sleep flock; do ln -s "$(command -v "$t")" "$FBD/$t"; done
cp "$STUB/esbmc" "$FBD/esbmc"
out="$(PATH="$FBD" STUB_MODE=SUCCESSFUL XDG_CACHE_HOME="$SCRATCH/notadir/inner" bash "$FV" "$C")"
rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q "^PASS: $C"; then
    ok "⑳ 建目录失败（ENOTDIR）→fail-open 直跑 PASS rc0"
else
    bad "⑳ ENOTDIR 臂异常: rc=$rc out=[$out]"
fi

# ㉑ 互斥真值（照 ocr-queue-gate-selftest ③b 家法）：holder 先 LOCKED 握手（防 startup 竞速假红）持【共享-s】锁——
# 正确 -x 请求仍冲突排队；脚本侧误退 -s 立即抢到 ms<1200 变红（双守卫，-x holder 挡不住 -s 互退）
MARK="$SCRATCH/holder-ready"
# shellcheck disable=SC2016 # MARK 经环境传入 -c 壳展开，单引号系有意（防父壳提前展开）
MARK="$MARK" flock -s "$SCRATCH/cache/formal-verify.lock" -c 'echo LOCKED > "$MARK"; sleep 1.5' &
hold=$!
n=0
until [ -f "$MARK" ] || [ "$n" -ge 100 ]; do
    sleep 0.05
    n=$((n + 1))
done # 握手等待（5s 顶防 holder 夭折挂死）
t0=$(date +%s%N)
out="$(run_fv SUCCESSFUL "$C")"
rc=$?
t1=$(date +%s%N)
wait "$hold"
ms=$(((t1 - t0) / 1000000))
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q "^PASS: $C" && [ "$ms" -ge 1200 ]; then
    ok "㉑ 互斥排队：背景持锁 1.5s 真调用阻塞 ${ms}ms 后 PASS rc0"
else
    bad "㉑ 互斥异常: rc=$rc ms=$ms（<1200 即未排队）out=[$out]"
fi

# ㉒ C 臂 rc=137（KILL 路/OM 击杀）→工具错 FAIL（不落超时臂，rc 原样透传；stub 直退 137 免等 -k 宽限）
out="$(run_fv K137 "$C")"
rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -q "工具错误（rc=137" && ! printf '%s\n' "$out" | grep -q "超时"; then
    ok "㉒ C 臂 rc137→工具错 FAIL（不冒充超时/验证结论）"
else
    bad "㉒ C 臂 137 异常: rc=$rc out=[$out]"
fi

# ㉓ py 双臂 rc=137→SKIP 未完成 rc0（KILL 路/OOM 不冒充「验证失败附反例」，不阻断）
out="$(run_fv K137 "$PY")"
rc=$?
if [ "$rc" -eq 0 ] && [ "$(printf '%s\n' "$out" | grep -c '验证未完成')" -eq 2 ] && ! printf '%s\n' "$out" | grep -q "^FAIL:"; then
    ok "㉓ py 臂 rc137×2→SKIP 未完成 rc0"
else
    bad "㉓ py 臂 137 异常: rc=$rc out=[$out]"
fi

# ㉔ py esbmc unwinding 断言违例→SKIP 未完成 rc0（FAILED 独行但含 unwinding assertion＝界不足，不阻断）
out="$(run_fv UNWIND "$PY")"
rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q "unwinding 断言违例＝验证未完成" && ! printf '%s\n' "$out" | grep -q "^FAIL:"; then
    ok "㉔ unwinding 断言违例→SKIP 未完成 rc0"
else
    bad "㉔ unwinding 臂异常: rc=$rc out=[$out]"
fi

# ㉕㉖ py esbmc 转换失败两形态→SKIP 工具域缺口 rc0（CONV4=文本＋rc4、CONV6=裸 rc6 钉 rc 判据腿）
out="$(run_fv CONV4 "$PY")"
rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q "转换失败＝工具域缺口（rc=4" && printf '%s\n' "$out" | grep -q "CONVERSION ERROR"; then
    ok "㉕ CONVERSION ERROR rc4→SKIP 工具域缺口 rc0"
else
    bad "㉕ 转换失败臂异常: rc=$rc out=[$out]"
fi
out="$(run_fv CONV6 "$PY")"
rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q "转换失败＝工具域缺口（rc=6"; then
    ok "㉖ 裸 rc6→SKIP 工具域缺口 rc0"
else
    bad "㉖ rc6 臂异常: rc=$rc out=[$out]"
fi

# ㉗ unwinding 子串回显伪造→FAIL 不降级（类别段判据：真 assertion 类别在场压过注入的 unwinding 噪声）
out="$(run_fv SPOOFUW "$PY")"
rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -q "^FAIL: $PY" && ! printf '%s\n' "$out" | grep -q "unwinding 断言违例"; then
    ok "㉗ SPOOFUW 伪造→FAIL rc1 不降级 SKIP"
else
    bad "㉗ 伪造降级臂异常: rc=$rc out=[$out]"
fi

# ㉘ 零性质 SUCCESSFUL→SKIP 防假 PASS（vacuous PASS 不冒充数学证明，B-R2 F1）
out="$(run_fv NOVCC "$PY")"
rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q "零可验性质" && ! printf '%s\n' "$out" | grep -q "有界数学证明"; then
    ok "㉘ 零 VCC→SKIP 防假 PASS rc0"
else
    bad "㉘ 零 VCC 臂异常: rc=$rc out=[$out]"
fi

# ㉙ esbmc rc125（FV_TIMEOUT 非法值）→FAIL 工具错 fail-closed（对齐 C 臂既有合同，B-R2 F2）
out="$(run_fv T125 "$PY")"
rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -q "工具错误（rc=125" && ! printf '%s\n' "$out" | grep -q "无裁定"; then
    ok "㉙ rc125→FAIL 工具错 rc1"
else
    bad "㉙ rc125 臂异常: rc=$rc out=[$out]"
fi

# ㉚ crosshair 模块加载即崩→SKIP 不冒充反例 rc0（verify 门 A4 场景）
out="$(run_fv IMPFAIL "$PY")"
rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q "无法加载模块＝无可检证据" && ! printf '%s\n' "$out" | grep -q "^FAIL:"; then
    ok "㉚ IMPFAIL 加载崩→SKIP rc0"
else
    bad "㉚ IMPFAIL 臂异常: rc=$rc out=[$out]"
fi

# ㉛ FAIL 落盘契约：dump 建于 cwd 的 .review-loop（run_fv 已 cd 进 SCRATCH）、完整输出未截断（filler-1 在）、提示行指向该文件
out="$(run_fv FAILED "$C")"
rc=$?
log="$(printf '%s\n' "$out" | grep -oE 'formal-verify-a\.c-[0-9]+(-[0-9]+)?\.log' | head -1)" # (-N)? 容忍同名同秒重掷后缀——前置 FAIL 用例的 dump 与本例同秒时合法出现
if [ "$rc" -eq 1 ] && [ -n "$log" ] && [ -f "$SCRATCH/.review-loop/$log" ] &&
    grep -q "filler-1" "$SCRATCH/.review-loop/$log" && grep -q "VERIFICATION FAILED" "$SCRATCH/.review-loop/$log" &&
    printf '%s\n' "$out" | grep -q "完整输出: .review-loop/$log"; then
    ok "㉛ FAIL→完整落盘（filler-1 在＝未截断）＋提示行指向 dump"
else
    bad "㉛ FAIL 落盘异常: rc=$rc log=[$log] out=[$out]"
fi

# ㉜ PASS/SKIP 零写入：清场后 PASS+SKIP 混跑，.review-loop 不得被创建
rm -rf "$SCRATCH/.review-loop"
out="$(run_fv SUCCESSFUL "$C" "$MD")"
rc=$?
if [ "$rc" -eq 0 ] && [ ! -e "$SCRATCH/.review-loop" ]; then
    ok "㉜ PASS/SKIP 零写入（.review-loop 未创建）"
else
    bad "㉜ 零写入异常: rc=$rc exists=$([ -e "$SCRATCH/.review-loop" ] && echo yes || echo no)"
fi

# ㉝ py 双臂双 FAIL 同 basename 落盘→两文件互不覆盖（同秒走 -N 后缀重掷，跨秒异名同效）
rm -rf "$SCRATCH/.review-loop"
out="$(run_fv FAILED "$PY")"
rc=$?
n1="$(find "$SCRATCH/.review-loop" -type f -name 'formal-verify-t.py-*.log' 2>/dev/null | wc -l)"                                            # 行内理由：红路径 .review-loop 可合法缺席（dump 未写），find 报错系噪音；rc/n 已在 bad 消息还原现场
if [ "$rc" -eq 1 ] && [ "$n1" -eq 2 ] && grep -h "false when calling" "$SCRATCH/.review-loop"/formal-verify-t.py-*.log >/dev/null 2>&1; then # 行内理由：green 路径 grep 必命中，drop 系条件静默用法
    ok "㉝ py 双臂双 FAIL→两文件互不覆盖（-N 重掷/异名同效）"
else
    bad "㉝ 双臂落盘异常: rc=$rc n=$n1"
fi

# ㉞ 落盘 fail-open：.review-loop 为普通文件→dump 64 连败弃写，WARN 仅 stderr 一行，判定与 rc 不受影响
rm -rf "$SCRATCH/.review-loop"
touch "$SCRATCH/.review-loop" # 占位成普通文件：mkdir 必败→ENOTDIR，root/非 root 行为一致（chmod 法在 root 下失效）
out="$(run_fv FAILED "$C" 2>&1)"
rc=$?
rm -f "$SCRATCH/.review-loop"
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -q "^FAIL: $C" &&
    [ "$(printf '%s\n' "$out" | grep -c 'WARN: FAIL 完整输出落盘失败')" -eq 1 ] &&
    ! printf '%s\n' "$out" | grep -q '^完整输出:' && printf '%s\n' "$out" | grep -q "filler-30"; then
    ok "㉞ 落盘失败 fail-open：WARN 一行不阻断判定与 rc"
else
    bad "㉞ fail-open 臂异常: rc=$rc out=[$out]"
fi

# ㉟ 内存闸旋钮溢出守卫：≥13 位纯数字→落回缺省 4096（MB×2^20 溢出 int64 回绕负值＝prlimit 静默无闸——评审环三分册 B/C 册双中，stub limits 取证）
: >"$FV_LOG" # 共享日志先截断：tail -1 断言只认本次调用（防上游遗留同值尾行致守卫坏了也绿）
out="$(FV_ESBMC_AS_MB=9000000000000 run_fv SUCCESSFUL "$C")"
rc=$?
if [ "$rc" -eq 0 ] && tail -1 "$FV_LOG" | grep -q "Max address space 4294967296"; then
    ok "㉟ ≥13 位内存闸旋钮落回缺省 4096（int64 溢出守卫在位）"
else
    bad "㉟ 溢出守卫臂异常: rc=$rc limits=[$(tail -1 "$FV_LOG")]"
fi

# ㊱ 合法巨值直通：18000 旋钮→施限 ≥18000MB（内核页粒度只上调不下调；大核例外路径不被守卫误伤）
: >"$FV_LOG"
out="$(FV_ESBMC_AS_MB=18000 run_fv SUCCESSFUL "$C")"
rc=$?
v18="$(tail -1 "$FV_LOG" | tr -s " " | grep -o "Max address space [0-9]*" | grep -o "[0-9]*$")"
if [ "$rc" -eq 0 ] && [ -n "$v18" ] && [ "$v18" -ge 18874368000 ]; then
    ok "㊱ 18000 合法巨值直通（施限 $v18 ≥18000MB）"
else
    bad "㊱ 直通臂异常: rc=$rc v=[$v18]"
fi

# ㊲ XH 旋钮守卫＋接线双钉：≥13 位→crosshair 臂落回缺省 4G；18000→施限 ≥18000MB（FV_XH_CAP 若误接 FV_ESBMC_AS_MB，直通断言必红＝swap 回归可检）
: >"$FV_LOG"
out="$(FV_XH_AS_MB=9000000000000 run_fv NOCHECK "$PY")"
rc=$?
if [ "$rc" -eq 0 ] && tail -1 "$FV_LOG" | grep -q "Max address space 4294967296"; then
    ok "㊲ XH ≥13 位旋钮落回缺省 4G（对称守卫在位）"
else
    bad "㊲ XH 守卫臂异常: rc=$rc limits=[$(tail -1 "$FV_LOG")]"
fi
: >"$FV_LOG"
out="$(FV_XH_AS_MB=18000 run_fv NOCHECK "$PY")"
rc=$?
vxh="$(tail -1 "$FV_LOG" | tr -s " " | grep -o "Max address space [0-9]*" | grep -o "[0-9]*$")"
if [ "$rc" -eq 0 ] && [ -n "$vxh" ] && [ "$vxh" -ge 18874368000 ]; then
    ok "㊲ XH 18000 直通（施限 $vxh ≥18000MB＝接线正向钉在位）"
else
    bad "㊲ XH 接线臂异常: rc=$rc v=[$vxh]"
fi

# ⑧ 不存在文件→SKIP rc0（写后即删竞态 fail-open）
out="$(run_fv SUCCESSFUL "$GHOST")"
rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q "^SKIP: $GHOST"; then
    ok "⑧ 不存在文件→SKIP rc0（fail-open）"
else
    bad "⑧ 不存在文件臂异常: rc=$rc out=[$out]"
fi

# ⑨ stub 输出 no checkable functions rc0→SKIP rc0（防假 PASS 提示在场）
out="$(run_fv NOCHECK "$PY")"
rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q "^SKIP: $PY" && printf '%s\n' "$out" | grep -q "pre:/post: 契约"; then
    ok "⑨ no checkable functions→SKIP rc0＋补契约提示"
else
    bad "⑨ no-checkable 臂异常: rc=$rc out=[$out]"
fi

# ⑩ 缺工具（PATH 剥 stub 目录，realbin 只给脚本自需 coreutils）→SKIP+提示 rc0（C/Py 两臂各验一次）
REALBIN="$SCRATCH/realbin"
mkdir -p "$REALBIN"
for t in bash grep tail head timeout sleep; do ln -s "$(command -v "$t")" "$REALBIN/$t"; done
out="$(PATH="$REALBIN" bash "$FV" "$C")"
rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q "^SKIP: $C" && printf '%s\n' "$out" | grep -q "esbmc 未安装"; then
    ok "⑩a 缺 esbmc→SKIP rc0＋安装提示"
else
    bad "⑩a 缺工具臂异常: rc=$rc out=[$out]"
fi
out="$(PATH="$REALBIN" bash "$FV" "$PY")"
rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q "^SKIP: $PY" && printf '%s\n' "$out" | grep -q "crosshair 未安装"; then
    ok "⑩b 缺 crosshair→SKIP rc0＋安装提示"
else
    bad "⑩b 缺工具臂异常: rc=$rc out=[$out]"
fi

# ⑪ 无参数→rc64
PATH="$STUB:$PATH" bash "$FV" >/dev/null 2>&1
rc=$?
if [ "$rc" -eq 64 ]; then
    ok "⑪ 无参数→rc64"
else
    bad "⑪ 无参数退出码异常: rc=$rc（期望 64）"
fi

echo "----------------------------------------"
echo "pass=$PASS fail=$FAIL"
[ "$FAIL" -eq 0 ]
