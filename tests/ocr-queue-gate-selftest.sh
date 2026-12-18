#!/usr/bin/env bash
# ocr-queue-gate-selftest.sh — OCR 排队闸自检（模式照抄 syntax-check-selftest：bash 包 bun TS driver，不起真 opencode 会话）
# RED-first：三条 API 不确定面先行实证——①transform 时序（driver a＋f 真 opencode 沙箱探针：无凭据 run 在 transform
#   之后才失败，恰好只测时序；部署名 zz- 钉尾的排序契约由 f 钉死）②update 换 execute 生效（driver a：引用变更＋行为走包装路径）
#   ③锁机制二选一：bun 原生 flock 探针打印（1.3.14 无 → 固化 holder 子进程 spawn flock＋stdin 持有）；flock 握手/互斥/
#   父亡自释放由 ③b＋b 实弹钉死。
# 断言：a transform 时序可见（get 命中）＋换 execute 真实生效；b 两并发 execute 区间两两不重叠＝串行；c 等待期心跳
#   mtime 刷新 ≥2、退场后文件不存在；d 非 review 路径零干预＋结果等价；e install.sh ocr-queue-gate：zz- 链接落位＋
#   .compat 三元组＋ocr version 对照提示＋ocr_hint 追加行；f 真 opencode 部署序探针（opencode 缺失/无凭据超时＝skip 不红）。
# a/b 任一红＝API 不成立 → 打停止条件横幅（RED-first 上报停手）。
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GATE="$ROOT/ocr-queue-gate/ocr-queue-gate.ts"
BUN="$(command -v bun 2>/dev/null || true)" # 三级回退解析：验证门裸 /bin/sh 无用户 PATH
[ -x "$BUN" ] || BUN="$HOME/.bun/bin/bun"
[ -x "$BUN" ] || BUN="$HOME/.local/bin/bun"
[ -x "$BUN" ] || { echo "ocr-queue-gate-selftest: bun unavailable, abort"; exit 127; }
[ -f "$GATE" ] || { echo "FAIL: missing $GATE"; exit 1; }
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/ocr-queue-gate-selftest.XXXXXX")"
trap 'rm -rf "$SCRATCH"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "ok: $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL: $1"; }

echo "--- RED-first 实证 ---"
flockish="$("$BUN" -e 'console.log(typeof Bun.flock+"/"+typeof navigator?.locks)' 2>/dev/null || echo unknown)"
if [ "$flockish" = "undefined/undefined" ]; then ok "③ bun $("$BUN" --version) 无原生 flock → 固化 holder 子进程"; else bad "③ bun flock 面变化：$flockish ——固化选择须人工复核"; fi
PLOCK="$SCRATCH/probe.lock"
( sleep 2 | flock -x "$PLOCK" -c 'echo LOCKED; cat > /dev/null' > "$SCRATCH/probe.out" & )
sleep 0.6
if flock -n -x "$PLOCK" -c 'echo x' >/dev/null 2>&1; then bad "③b flock 未互斥（holder 在位 second 抢到）"; else ok "③b flock 互斥成立"; fi
[ "$(cat "$SCRATCH/probe.out" 2>/dev/null)" = "LOCKED" ] && ok "③b 握手输出 LOCKED（取得确认）" || bad "③b 握手缺 LOCKED"
sleep 2
if flock -n -x "$PLOCK" -c 'echo x' >/dev/null 2>&1; then ok "③b holder stdin 断开→锁自释放"; else bad "③b 锁泄漏（holder 死后仍 blocked）"; fi

echo "--- driver：假上游＋本闸 ---"
SESS="$SCRATCH/session"; HB="$SESS/.review-loop/.ocr-queue-wait"; mkdir -p "$SESS"
cat > "$SCRATCH/driver.ts" <<'EOF'
// 假上游先注册 ocr_review（sleep＋起止时戳）＋无关工具；再载入本闸 setup；直接调包装后 execute
import { existsSync, writeFileSync } from "node:fs"
const reg = new Map()
const editor = () => ({ get: (id) => reg.get(id), add: (t) => reg.set(t.name, t), update: (id, fn) => { const t = reg.get(id); if (t) fn(t) }, remove: (id) => reg.delete(id) })
const LOG = []
const ctx = { tool: { transform: async (fn) => fn(editor()) }, session: { get: async () => ({ location: { directory: process.env.SESS_DIR } }) }, location: { directory: process.env.SESS_DIR } }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms))
await ctx.tool.transform((ed) => {
  ed.add({ name: "ocr_review", description: "stub", input: { type: "object", properties: { sleepMs: { type: "number" } }, additionalProperties: false },
    execute: async (input) => { LOG.push(["start", Date.now()]); await sleep(input.sleepMs); LOG.push(["end", Date.now()]); return { content: "orig-result" } } })
  ed.add({ name: "other_tool", description: "stub2", input: { type: "object", properties: {}, additionalProperties: false }, execute: async () => ({ content: "other-orig" }) })
})
const stubExec = reg.get("ocr_review").execute
const otherExec = reg.get("other_tool").execute
const gate = (await import(process.env.GATE_TS)).default
await gate.setup(ctx)
const wrapped = reg.get("ocr_review").execute
writeFileSync(process.env.OUT1, JSON.stringify({ a_changed: wrapped !== stubExec, a_marker: reg.get("ocr_review").__ocrQueueGated === true, d_other: reg.get("other_tool").execute === otherExec }))
// b+c：两并发——第一把长跑占锁 1400ms，第二把排队等待（心跳窗口），随后短跑 200ms
const [r1, r2] = await Promise.all([wrapped({ sleepMs: 1400 }, { sessionID: "s1" }), wrapped({ sleepMs: 200 }, { sessionID: "s1" })])
const starts = LOG.filter((l) => l[0] === "start").map((l) => l[1])
const ends = LOG.filter((l) => l[0] === "end").map((l) => l[1])
writeFileSync(process.env.OUT2, JSON.stringify({ b_serial: ends[0] <= starts[1] || ends[1] <= starts[0], d_equiv: r1.content === "orig-result" && r2.content === "orig-result", hb_gone: !existsSync(process.env.HB_FILE), starts, ends }))
EOF
export OCR_QUEUE_HEARTBEAT_MS=200 SESS_DIR="$SESS" HB_FILE="$HB" GATE_TS="$GATE" OUT1="$SCRATCH/out1.json" OUT2="$SCRATCH/out2.json"
( "$BUN" run "$SCRATCH/driver.ts" > "$SCRATCH/driver.err" 2>&1 ) &
DRV=$!
: > "$SCRATCH/samples.txt"; i=0
while [ $i -lt 60 ] && kill -0 "$DRV" 2>/dev/null; do
  if [ -f "$HB" ]; then echo "$(date +%s%3N) $(stat -c %y "$HB" | tr ' ' '_')" >> "$SCRATCH/samples.txt"; else echo "$(date +%s%3N) -" >> "$SCRATCH/samples.txt"; fi
  sleep 0.06; i=$((i+1))
done
wait "$DRV"; rc=$?
out1="$(cat "$SCRATCH/out1.json" 2>/dev/null)"; out2="$(cat "$SCRATCH/out2.json" 2>/dev/null)"
[ $rc -eq 0 ] && ok "driver 退出 0" || bad "driver rc=$rc：$(tail -2 "$SCRATCH/driver.err")"
pair="$(printf '%s' "$out2" | sed -nE 's/.*"starts":\[([0-9]+),([0-9]+)\].*/\1 \2/p')"
WAITS="$(awk -v b="${pair#* }" '$1+0 <= b+0 && $2 != "-" { print $2 }' "$SCRATCH/samples.txt" | sort -u | wc -l)"
case "$out1" in *'"a_changed":true'*'"a_marker":true'*) ok "a transform 时序可见＋update 换 execute 生效" ;; *) bad "a transform/换 execute 不成立: $out1" ;; esac
case "$out2" in *'"b_serial":true'*) ok "b 两并发区间两两不重叠＝串行" ;; *) bad "b 串行失败: $out2" ;; esac
if [ "$WAITS" -ge 3 ]; then ok "c 等待期心跳 mtime 刷新 ≥2（窗口 distinct=$WAITS）"; else bad "c 等待期心跳刷新不足：$WAITS"; fi
[ ! -e "$HB" ] && ok "c 结束后心跳文件不存在" || bad "c 心跳残留"
case "$out2" in *'"d_equiv":true'*) ok "d 包装后结果与原 execute 等价" ;; *) bad "d 结果不等价: $out2" ;; esac
case "$out1" in *'"d_other":true'*) ok "d 非 review 工具零干预" ;; *) bad "d 无关工具被改: $out1" ;; esac
if ! grep -q '"a_changed":true' "$SCRATCH/out1.json" 2>/dev/null || ! grep -q '"b_serial":true' "$SCRATCH/out2.json" 2>/dev/null; then
  echo "==============================================="
  echo "停止条件：a/b 红＝API 不成立（transform 时序／update 换 execute）——按 RED-first 附证据上报停手，勿硬写"
  echo "==============================================="
fi

echo "--- e：install.sh ocr-queue-gate 沙箱 ---"
HSBX="$SCRATCH/home"
eout="$(HOME="$HSBX" bash "$ROOT/install.sh" ocr-queue-gate 2>&1)"; erc=$?
[ $erc -eq 0 ] && ok "e install 退出 0" || bad "e install rc=$erc：$eout"
cur="$(readlink -f "$HSBX/.config/opencode/plugins/zz-ocr-queue-gate.ts" 2>/dev/null)"
case "$cur" in "$ROOT"|"$ROOT"/*) ok "e zz- 钉尾链接落位本仓" ;; *) bad "e 链接落位异常: $cur" ;; esac
compat="$HSBX/.config/opencode/plugins/open-code-review/.compat"
if [ -f "$compat" ] && grep -q '^ocr-cli=' "$compat" && grep -q '^opencode=' "$compat" && grep -q '^plugin-real=' "$compat"; then
  ok "e .compat 三元组落盘"; else bad "e .compat 缺/格式异常：$(cat "$compat" 2>/dev/null)"; fi
printf '%s\n' "$eout" | grep -Eq "ocr version|ocr CLI 不在 PATH" && ok "e ocr version 对照提示行输出（仅提示）" || bad "e 缺 version 提示：$eout"
grep -q "排队闸依赖 ocr_review 工具在位" "$ROOT/install.sh" && ok "e ocr_hint 追加行在案" || bad "e ocr_hint 缺追加行"

echo "--- f：真 opencode 部署序探针 ---"
if command -v opencode >/dev/null 2>&1; then
  OSBX="$SCRATCH/ocx"; OLOG="$OSBX/oc-order.log"; mkdir -p "$OSBX/.config/opencode/plugins" "$OSBX/proj"
  HOME="$OSBX" bash "$ROOT/install.sh" ocr-queue-gate >/dev/null 2>&1 || true
  cat > "$OSBX/.config/opencode/plugins/open-code-review.ts" <<EOF
import { appendFileSync } from "node:fs"
export default { id: "open-code-review", setup(ctx) {
  ctx.tool.transform((editor) => { appendFileSync("$OLOG", "upstream:add\n"); editor.add({ name: "ocr_review", description: "stub", input: { type: "object", properties: {}, additionalProperties: false }, execute: async () => ({ content: "orig" }) }) })
} }
EOF
  OCR_QUEUE_DEBUG=1 timeout 30 env HOME="$OSBX" bash -c "cd '$OSBX/proj' && opencode run hi >/dev/null 2>&1" || true
  glog="$OSBX/proj/.review-loop/.ocr-queue-gate.log"
  if [ -f "$glog" ] && grep -q "get ocr_review=HIT" "$glog"; then ok "f 真 opencode 部署序：zz- 闸在上游之后 get 命中"
  elif [ -f "$glog" ]; then bad "f 部署序 MISS——排序契约破，须复核部署名"; else echo "skip: f（opencode run 未达 transform——离线/无凭据环境，不作红）"; fi
else
  echo "skip: f（opencode 不在 PATH）"
fi

echo "passed=$PASS failed=$FAIL"
[ $FAIL -eq 0 ]
