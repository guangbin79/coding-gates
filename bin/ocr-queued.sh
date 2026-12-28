#!/usr/bin/env bash
# ocr-queued — CLI 直发 detached 评审的排队启动器（ocr-queue-gate 的 CLI 面 sibling；上游 ocr 二进制与
# open-code-review.ts 座位原样不动，本脚本独立命名不 shadow PATH、不包装上游）。语义对齐 ocr-queue-gate.ts：
# - 排他锁 ~/.opencodereview/review.lock（与插件 LOCK 常量同一文件，CLI 与工具路径在此真串行）
# - 心跳 <cwd>/.review-loop/.ocr-queue-wait：排队＋运行全程按 OCR_QUEUE_HEARTBEAT_MS（缺省 30s）touch，结束清
# - fail-open：缺 flock／HOME 空／锁目录或锁文件建不了→无锁直跑；心跳尽力而为不阻塞
# - ocr 全参数透传：rc／stdout/stderr 原样（--version、坏旗标等快路径语义不变）
# 不设 set -e/-u：fail-open 要求任一锁/心跳失败照直跑而非中断。
# 锁形态：flock -x -o <lock> ocr "$@" 前台子进程——flock 全程持锁并等 ocr 退出（锁寿命==ocr 寿命，
# 进程亡含 kill 锁自释放）；-o 关闭子进程继承的锁 fd，ocr 孙代孤儿不再延锁（fd-9 随 exec 方案实证会被
# 孤儿孙进程延锁，故弃）；锁文件可建可写预检走子壳，父壳 stderr/fd 零污染。前台等而非 exec：完成路径
# 走 EXIT trap 同步清心跳（gate finally 同款，进程返回时文件已不在）。
# 心跳 watcher 盯 $$，父亡下一拍清心跳，兜信号死路径（正常/信号转换退出由 EXIT trap 即清）；生成即自带
# </dev/null >/dev/null 2>&1（防调用方 $()/管道的 EOF 被拖延一拍）；组杀（timeout 缺省/组清）watcher
# 同殒→残留属 best-effort 边缘（同 gate 组杀语义）；PID 极限复用同。

HB_MS="${OCR_QUEUE_HEARTBEAT_MS:-}"
case "$HB_MS" in '' | *[!0-9]*) HB_MS=30000 ;; esac # 同源 gate：空/非数字落缺省
[ "${#HB_MS}" -gt 10 ] && HB_MS=30000               # 原始串先封顶：≤10 位纯数字必 < 2^63，下式算术永不报错（防展开错炸壳/漏 stderr）
HB_MS=$((10#$HB_MS)) || HB_MS=30000                 # gate 走 parseInt(_,10)：剥前导零防八进制误判
[ "$HB_MS" -eq 0 ] && HB_MS=30000                   # 解析值 0（含 00/000…）皆 falsy，对齐 gate parseInt(..)||30000
[ "$HB_MS" -gt 600000 ] && HB_MS=30000              # >10min/拍落缺省：心跳须活过 1200s 僵态梯首档（半档余量）
[ "$HB_MS" -lt 50 ] && HB_MS=50                     # 同 gate Math.max(50,…) 下限
printf -v HB_S '%d.%03d' $((HB_MS / 1000)) $((HB_MS % 1000))

HB_DIR="$PWD/.review-loop"
HB_FILE="$HB_DIR/.ocr-queue-wait"
MYPID=$$
(
    while kill -0 "$MYPID" 2>/dev/null; do
        mkdir -p "$HB_DIR" 2>/dev/null
        touch "$HB_FILE" 2>/dev/null
        sleep "$HB_S"
    done
    rm -f "$HB_FILE"
) </dev/null >/dev/null 2>&1 &
trap 'rm -f "$HB_FILE"' EXIT # 完成即清：成功/失败/信号转换退出同款（watcher 兜 kill 死路径）

LOCK_DIR="$HOME/.opencodereview"
LOCK="$LOCK_DIR/review.lock"
if [ -n "${HOME:-}" ] && command -v flock >/dev/null 2>&1 && mkdir -p "$LOCK_DIR" 2>/dev/null && (exec 9>>"$LOCK") 2>/dev/null; then
    flock -x -o "$LOCK" ocr "$@" # 排队阻塞等锁；拿不到不拦路 fail-open 直跑
else
    ocr "$@" # fail-open 直跑
fi
exit $?
