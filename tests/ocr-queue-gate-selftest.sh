#!/usr/bin/env bash
# ocr-queue-gate-selftest.sh — OCR 排队闸自检（模式照抄 syntax-check-selftest：bash 包 bun TS driver，不起真 opencode 会话）
# RED-first：三条 API 不确定面先行实证——①transform 时序（driver a＋f 真 opencode 沙箱探针：无凭据 run 在 transform
#   之后才失败，恰好只测时序；部署名 zz- 钉尾的排序契约由 f 钉死）②update 换 execute 生效（driver a：引用变更＋行为走包装路径）
#   ③锁机制二选一：bun 原生 flock 探针打印（1.3.14 无 → 固化 holder 子进程 spawn flock＋stdin 持有）；flock 握手/互斥/
#   父亡自释放由 ③b＋b 实弹钉死。
# 断言：a transform 时序可见（get 命中）＋换 execute 真实生效＋重复 transform 幂等（单调用恰一对起止）；b 两并发
#   异会话 execute 区间不重叠＝机器级串行（锁为 homedir 级非会话级）；c 等待期心跳（按排队者自身会话文件归因）mtime
#   刷新 ≥2、退场后文件不存在；d 非 review 路径零干预＋结果等价；e install.sh ocr-queue-gate：zz- 链接落位＋.compat
#   三元组＋ocr version 对照提示＋插件缺位警示＋ocr_hint 追加行；f 真 opencode 部署序探针（缺失/无凭据＝skip 不红）。
# driver 全程 HOME 沙箱（锁落 $SCRATCH，不碰真机锁）＋timeout 有界；a/b 任一红＝API 前提不成立或环境缺件（对照 ③ 探针定性）。
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
GATE="$ROOT/ocr-queue-gate/ocr-queue-gate.ts"
BUN="$(command -v bun 2>/dev/null || true)" # 三级回退解析：验证门裸 /bin/sh 无用户 PATH
[ -x "$BUN" ] || BUN="$HOME/.bun/bin/bun"
[ -x "$BUN" ] || BUN="$HOME/.local/bin/bun"
[ -x "$BUN" ] || {
    echo "ocr-queue-gate-selftest: bun unavailable, abort"; exit 127
}
[ -f "$GATE" ] || {
    echo "FAIL: missing $GATE"; exit 1
}
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/ocr-queue-gate-selftest.XXXXXX")"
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

echo "--- RED-first 实证 ---"
flockish="$("$BUN" -e 'console.log(typeof Bun.flock+"/"+typeof navigator?.locks)' 2>/dev/null || echo unknown)"
if [ "$flockish" = "undefined/undefined" ]; then ok "③ bun $("$BUN" --version) 无原生 flock → 固化 holder 子进程"; else bad "③ bun flock 面变化：$flockish ——固化选择须人工复核"; fi
if command -v flock >/dev/null 2>&1; then
    PLOCK="$SCRATCH/probe.lock"
    (sleep 5 | flock -x "$PLOCK" -c 'echo LOCKED; cat > /dev/null' >"$SCRATCH/probe.out" &)
    h=""
    n=0
    while [ "$h" != "LOCKED" ] && [ "$n" -lt 30 ]; do
        h="$(cat "$SCRATCH/probe.out" 2>/dev/null)"
        sleep 0.1
        n=$((n + 1))
    done
    [ "$h" = "LOCKED" ] && ok "③b 握手输出 LOCKED（取得确认）" || bad "③b 握手缺 LOCKED（3s 未达）"
    if flock -n -x "$PLOCK" -c 'echo x' >/dev/null 2>&1; then bad "③b flock 未互斥（holder 在位 second 抢到）"; else ok "③b flock 互斥成立"; fi
    sleep 5
    if flock -n -x "$PLOCK" -c 'echo x' >/dev/null 2>&1; then ok "③b holder stdin 断开→锁自释放"; else bad "③b 锁泄漏（holder 死后仍 blocked）"; fi
else
    bad "③b flock 不在 PATH——util-linux 缺件，锁语义探针无法裁定（缺件≠互斥成立）"
fi

echo "--- driver：假上游＋本闸（HOME 沙箱＋timeout 有界）---"
SESS="$SCRATCH/session"
HB2="$SESS/s2/.review-loop/.ocr-queue-wait"
DRVHOME="$SCRATCH/drvhome"
mkdir -p "$SESS" "$DRVHOME"
cat >"$SCRATCH/driver.ts" <<'EOF'
// 假上游先注册 ocr_review（sleep＋起止时戳按会话）＋无关工具；再载入本闸 setup；直接调包装后 execute
import { existsSync, writeFileSync } from "node:fs"
const reg = new Map()
const editor = () => ({ get: (id) => reg.get(id), add: (t) => reg.set(t.name, t), update: (id, fn) => { const t = reg.get(id); if (t) fn(t) }, remove: (id) => reg.delete(id) })
const LOG = []
const hbOf = (sid) => `${process.env.SESS_DIR}/${sid}/.review-loop/.ocr-queue-wait`
const ctx = { tool: { transform: async (fn) => fn(editor()) }, session: { get: async ({ sessionID }) => ({ location: { directory: `${process.env.SESS_DIR}/${sessionID}` } }) }, location: { directory: process.env.SESS_DIR } }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms))
await ctx.tool.transform((ed) => {
  ed.add({ name: "other_tool", description: "stub2", input: { type: "object", properties: {}, additionalProperties: false }, execute: async () => ({ content: "other-orig" }) })
  if (process.env.GATE_SCENARIO !== "miss") // miss=评审器更换负例：ocr_review 缺席
    ed.add({ name: "ocr_review", description: "stub", input: { type: "object", properties: { sleepMs: { type: "number" } }, additionalProperties: false },
      execute: async (input, toolCtx) => { LOG.push(["start", Date.now(), toolCtx.sessionID]); await sleep(input.sleepMs); LOG.push(["end", Date.now(), toolCtx.sessionID]); return { content: "orig-result" } } })
})
const stubExec = reg.get("ocr_review")?.execute
const otherExec = reg.get("other_tool").execute
const gate = (await import(process.env.GATE_TS)).default
await gate.setup(ctx)
if (process.env.GATE_SCENARIO === "miss") {
  writeFileSync(process.env.OUT1, JSON.stringify({ miss_noop: reg.get("ocr_review") === undefined && reg.get("other_tool").execute === otherExec }))
  process.exit(0)
}
const wrapped = reg.get("ocr_review").execute
await gate.setup(ctx) // 重复 transform：标记须防重入——不得二次包装（单调用恰一对起止可证）
const before = LOG.length
await wrapped({ sleepMs: 30 }, { sessionID: "s0" })
const noDouble = LOG.length === before + 2 && reg.get("ocr_review").execute === wrapped
writeFileSync(process.env.OUT1, JSON.stringify({ a_changed: wrapped !== stubExec, a_marker: reg.get("ocr_review").__ocrQueueGated === true, d_other: reg.get("other_tool").execute === otherExec, noDouble }))
// b+c：s1 先占锁（300ms 后才发 s2，排队归因确定），s2 异会话排队等待——锁 homedir 级非会话级的证据面
const p1 = wrapped({ sleepMs: 1400 }, { sessionID: "s1" })
await sleep(300)
const p2 = wrapped({ sleepMs: 200 }, { sessionID: "s2" })
const [r1, r2] = await Promise.all([p1, p2])
const by = (tag, sid) => LOG.filter((l) => l[0] === tag && l[2] === sid).map((l) => l[1])
const s1s = by("start", "s1")[0], s1e = by("end", "s1")[0], s2s = by("start", "s2")[0], s2e = by("end", "s2")[0]
writeFileSync(process.env.OUT2, JSON.stringify({ b_serial: (s1e <= s2s) || (s2e <= s1s), d_equiv: r1.content === "orig-result" && r2.content === "orig-result", hb_gone: !existsSync(hbOf("s1")) && !existsSync(hbOf("s2")) && !existsSync(hbOf("s0")), s2_start: s2s }))
EOF
(env OCR_QUEUE_HEARTBEAT_MS=200 SESS_DIR="$SESS" GATE_TS="$GATE" OUT1="$SCRATCH/out1.json" OUT2="$SCRATCH/out2.json" HOME="$DRVHOME" timeout 30 "$BUN" run "$SCRATCH/driver.ts" >"$SCRATCH/driver.err" 2>&1) &
DRV=$!
: >"$SCRATCH/samples.txt"
i=0
while [ "$i" -lt 60 ] && kill -0 "$DRV" 2>/dev/null; do
    if [ -f "$HB2" ]; then echo "$(date +%s%3N) $(stat -c %y "$HB2" | tr ' ' '_')" >>"$SCRATCH/samples.txt"; else echo "$(date +%s%3N) -" >>"$SCRATCH/samples.txt"; fi
    sleep 0.06
    i=$((i + 1))
done
wait "$DRV"
rc=$?
out1="$(cat "$SCRATCH/out1.json" 2>/dev/null)"
out2="$(cat "$SCRATCH/out2.json" 2>/dev/null)"
[ "$rc" -eq 0 ] && ok "driver 退出 0" || bad "driver rc=$rc：$(tail -2 "$SCRATCH/driver.err")"
S2START="$(printf '%s' "$out2" | sed -nE 's/.*"s2_start":([0-9]+).*/\1/p')"
WAITS="$(awk -v b="$S2START" '$1+0 <= b+0 && $2 != "-" { print $2 }' "$SCRATCH/samples.txt" | sort -u | wc -l)"
case "$out1" in *'"a_changed":true'*'"a_marker":true'*) ok "a transform 时序可见＋update 换 execute 生效" ;; *) bad "a transform/换 execute 不成立: $out1" ;; esac
case "$out1" in *'"noDouble":true'*) ok "a 重复 transform 幂等（无二次包装）" ;; *) bad "a 幂等失败: $out1" ;; esac
case "$out2" in *'"b_serial":true'*) ok "b 两并发异会话区间不重叠＝机器级串行" ;; *) bad "b 串行失败: $out2" ;; esac
if [ "$WAITS" -ge 3 ]; then ok "c 排队者自身心跳窗口 mtime 刷新 ≥2（distinct=$WAITS）"; else bad "c 等待期心跳刷新不足：$WAITS"; fi
[ ! -e "$HB2" ] && ok "c 结束后心跳文件不存在" || bad "c 心跳残留"
case "$out2" in *'"hb_gone":true'*) ok "c 两会话心跳文件均清（driver 侧）" ;; *) bad "c 心跳未清: $out2" ;; esac
case "$out2" in *'"d_equiv":true'*) ok "d 包装后结果与原 execute 等价" ;; *) bad "d 结果不等价: $out2" ;; esac
case "$out1" in *'"d_other":true'*) ok "d 非 review 工具零干预" ;; *) bad "d 无关工具被改: $out1" ;; esac
if ! grep -q '"a_changed":true' "$SCRATCH/out1.json" 2>/dev/null || ! grep -q '"b_serial":true' "$SCRATCH/out2.json" 2>/dev/null; then
    echo "==============================================="
    echo "停止条件：a/b 红＝API 前提不成立或环境缺件（对照上方 ③ 探针定性：transform 时序／update 换 execute／flock）——按 RED-first 附证据上报停手，勿硬写"
    echo "==============================================="
fi
mout="$(env GATE_SCENARIO=miss OCR_QUEUE_HEARTBEAT_MS=200 SESS_DIR="$SESS" GATE_TS="$GATE" OUT1="$SCRATCH/out-miss.json" HOME="$DRVHOME" timeout 30 "$BUN" run "$SCRATCH/driver.ts" 2>&1)"
mrc=$?
grep -q '"miss_noop":true' "$SCRATCH/out-miss.json" 2>/dev/null && [ "$mrc" -eq 0 ] && ok "miss 负例：ocr_review 缺席→闸 no-op 零干预" || bad "miss 负例失败 rc=$mrc：$mout$(cat "$SCRATCH/out-miss.json" 2>/dev/null)"

echo "--- e：install.sh ocr-queue-gate 沙箱 ---"
HSBX="$SCRATCH/home"
eout="$(HOME="$HSBX" bash "$ROOT/install.sh" ocr-queue-gate 2>&1)"
erc=$?
[ "$erc" -eq 0 ] && ok "e install 退出 0" || bad "e install rc=$erc：$eout"
cur="$(readlink -f "$HSBX/.config/opencode/plugins/zz-ocr-queue-gate.ts" 2>/dev/null)"
case "$cur" in "$ROOT" | "$ROOT"/*) ok "e zz- 钉尾链接落位本仓" ;; *) bad "e 链接落位异常: $cur" ;; esac
compat="$HSBX/.config/opencode/plugins/open-code-review/.compat"
if [ -f "$compat" ] && grep -q '^ocr-cli=' "$compat" && grep -q '^opencode=' "$compat" && grep -q '^plugin-real=' "$compat"; then
    ok "e .compat 三元组落盘"
else bad "e .compat 缺/格式异常：$(cat "$compat" 2>/dev/null)"; fi
printf '%s\n' "$eout" | grep -Eq "ocr version|ocr CLI 不在 PATH" && ok "e ocr version 对照提示行输出（仅提示）" || bad "e 缺 version 提示：$eout"
if command -v ocr >/dev/null 2>&1; then
    printf '%s\n' "$eout" | grep -q "上游 open-code-review.ts 缺位" && ok "e 插件缺位警示行（CLI 在位插件缺→no-op 预警）" || bad "e 缺插件缺位警示：$eout"
fi
grep -q "排队闸依赖 ocr_review 工具在位" "$ROOT/install.sh" && ok "e ocr_hint 追加行在案" || bad "e ocr_hint 缺追加行"

echo "--- f：真 opencode 部署序探针 ---"
if command -v opencode >/dev/null 2>&1; then
    OSBX="$SCRATCH/ocx"
    OLOG="$OSBX/oc-order.log"
    mkdir -p "$OSBX/.config/opencode/plugins" "$OSBX/proj"
    HOME="$OSBX" bash "$ROOT/install.sh" ocr-queue-gate >/dev/null 2>&1 || true
    cat >"$OSBX/.config/opencode/plugins/open-code-review.ts" <<EOF
import { appendFileSync } from "node:fs"
export default { id: "open-code-review", setup(ctx) {
  ctx.tool.transform((editor) => { appendFileSync("$OLOG", "upstream:add\n"); editor.add({ name: "ocr_review", description: "stub", input: { type: "object", properties: {}, additionalProperties: false }, execute: async () => ({ content: "orig" }) }) })
} }
EOF
    OCR_QUEUE_DEBUG=1 timeout 30 env HOME="$OSBX" bash -c "cd '$OSBX/proj' && opencode run hi >/dev/null 2>&1" || true
    glog="$OSBX/proj/.review-loop/.ocr-queue-gate.log"
    if [ -f "$glog" ] && grep -q "get ocr_review=HIT" "$glog"; then
        ok "f 真 opencode 部署序：zz- 闸在上游之后 get 命中"
    elif [ -f "$glog" ]; then bad "f 部署序 MISS——排序契约破，须复核部署名"; else echo "skip: f（opencode run 未达 transform——离线/无凭据环境，不作红）"; fi
else
    echo "skip: f（opencode 不在 PATH）"
fi

echo "passed=$PASS failed=$FAIL"
[ "$FAIL" -eq 0 ]
