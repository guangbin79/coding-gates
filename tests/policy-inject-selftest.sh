#!/usr/bin/env bash
# policy-inject-selftest.sh — policy-inject 插件自检（驱动形态照抄 syntax-check-selftest.sh：
# bash 包 bun TS driver 子进程加载插件导出、伪造会话上下文直接调 hook、断言结果——不起真 opencode 会话）
# 断言：① setup 注册会话启动注入（session.hook("context") 挂上回调）
#      ② 注入＝「[policy] 」前缀＋policy.md 全文（逐字对照仓文件）＋每会话一次（同 sid 二次去重）
#      ③ POLICY_INJECT_OFF=1 → 零 hook 注册（兄弟同款豁免）
#      ④ 运行时改 policy.md 后注入反映新内容（读时读证；scratch 副本驱动，仓文件只读不动）
#        ＋payload drift（无 system/无 sid）不抛掀 server＋legacy ctx（无 session.hook）不注册不抛
#        ＋symlink 部署形态（链接位加载）照常定位仓内真身兄弟 policy.md
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLUGIN="$ROOT/policy-inject/policy-inject.ts"
command -v bun >/dev/null 2>&1 || {
    echo "policy-inject-selftest: bun unavailable, abort"; exit 127
}
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/policy-inject-selftest.XXXXXX")"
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

# 逐字落盘门：仓 policy.md 必须恰含指定策略句（宽松空白，正文逐字）
POLICY_SENTENCE="检索策略：结构化代码检索/约束验证优先 AST 级工具，纯文本检索用文本工具；改写后必须运行测试；工具真源与欠账台账见本仓 docs/agents/knowledge/modules/toolchain.md"
if grep -qF "$POLICY_SENTENCE" "$ROOT/policy-inject/policy.md"; then
    ok "⓪ policy.md 逐字落盘（指定策略句在文）"
else
    bad "⓪ policy.md 缺指定策略句（非逐字落盘）"
fi

# scratch 副本（④ 编辑对象＝插件自定位兄弟）＋ symlink 部署形态夹具（链接位加载）
cp "$PLUGIN" "$SCRATCH/policy-inject.ts"
cp "$ROOT/policy-inject/policy.md" "$SCRATCH/policy.md"
mkdir -p "$SCRATCH/plugins"
ln -s "$SCRATCH/policy-inject.ts" "$SCRATCH/plugins/policy-inject.ts"

cat >"$SCRATCH/driver.ts" <<'EOF'
import fs from "node:fs"
const [scenario] = process.argv.slice(2)
const die = (msg) => { console.error(msg); process.exit(2) }
let hooked = null
const ctx = { session: { hook: (name, fn) => { hooked = { name, fn } } } }
const m = await import(process.env.PI_PLUGIN!)
await m.default.setup(ctx)
if (scenario === "reg") {
  if (!hooked || hooked.name !== "context" || typeof hooked.fn !== "function") die("setup 未注册 context 注入回调")
} else if (scenario === "inject") {
  const policy = fs.readFileSync(process.env.PI_POLICY!, "utf8").trim()
  const ev = { sessionID: "s1", system: [], messages: [] }
  await hooked.fn(ev)
  if (ev.system.length !== 1) die(`注入条数=${ev.system.length}，期望 1`)
  if (!ev.system[0].text.startsWith("[policy] ")) die("注入缺「[policy] 」前缀")
  if (ev.system[0].text !== `[policy] ${policy}`) die("注入正文 ≠ [policy] 前缀+policy.md 全文")
  const ev2 = { sessionID: "s1", system: [], messages: [] }
  await hooked.fn(ev2)
  if (ev2.system.length !== 0) die("同会话第二次注入未去重（每会话一次失效）")
} else if (scenario === "drift") {
  // 运行时改 policy.md（scratch 副本——本场景必须以 scratch 插件加载，realpath 兄弟=副本
  // policy.md；仓内原件只读不动）→ 新会话注入反映新内容（读时读证）
  fs.writeFileSync(process.env.PI_POLICY!, "新策略正文：改写后必须运行测试")
  const ev = { sessionID: "s2", system: [], messages: [] }
  await hooked.fn(ev)
  if (ev.system[0].text !== "[policy] 新策略正文：改写后必须运行测试") die("改 policy.md 后注入未反映新内容（非读时读证）")
  // payload drift fail-open：无 system / 缺 sid 不抛（掀 server 即红）
  await hooked.fn({ messages: [] })
  await hooked.fn({})
  // 空 policy.md：静默不注入
  fs.writeFileSync(process.env.PI_POLICY!, "")
  const ev3 = { sessionID: "s3", system: [], messages: [] }
  await hooked.fn(ev3)
  if (ev3.system.length !== 0) die("空 policy.md 未静默跳过")
} else if (scenario === "legacy") {
  const before = hooked
  await m.default.setup({}) // 无 session.hook 的 ctx 形态：fail-open 不注册不抛
  if (hooked !== before) die("legacy ctx 下仍注册 hook")
}
console.log("scenario-ok:" + scenario)
EOF

cat >"$SCRATCH/off.ts" <<'EOF'
process.env.POLICY_INJECT_OFF = "1";
let hooked: any = null;
const ctx: any = { session: { hook: (_n: string, _f: any) => { console.error("hook registered under POLICY_INJECT_OFF=1"); process.exit(1); } } };
const m = await import(process.env.PI_PLUGIN!);
await m.default.setup(ctx);
console.log("off-ok");
EOF

export PI_PLUGIN="$PLUGIN" PI_POLICY="$ROOT/policy-inject/policy.md"
run_drv() { bun run "$SCRATCH/driver.ts" "$1" 2>&1; }

if out="$(run_drv reg)"; then ok "① setup 注册 context 注入回调"; else bad "①: $out"; fi
if out="$(run_drv inject)"; then ok "② 注入＝[policy] 前缀+policy.md 全文+同会话去重"; else bad "②: $out"; fi
# ④ 漂移臂跑 scratch 副本（插件+policy 都指 scratch——写对象永不含仓内原件）
if out="$(PI_PLUGIN="$SCRATCH/policy-inject.ts" PI_POLICY="$SCRATCH/policy.md" run_drv drift)"; then ok "④ 改 policy.md 读时读证+payload drift fail-open+空正文静默"; else bad "④: $out"; fi
if out="$(run_drv legacy)"; then ok "④b legacy ctx（无 session.hook）fail-open 不注册"; else bad "④b: $out"; fi

# symlink 部署形态：经链接位加载（真实部署即 plugins/policy-inject.ts → 仓内真身），
# realpath 兄弟定位照常命中副本 policy.md（bun 模块解析任一形态都不得 miss）。
# ④ 漂移臂把副本改写/清空过——先复原副本再断言（副本=夹具，复原属夹具管理非仓写入）
cp "$ROOT/policy-inject/policy.md" "$SCRATCH/policy.md"
if out="$(PI_PLUGIN="$SCRATCH/plugins/policy-inject.ts" PI_POLICY="$SCRATCH/policy.md" run_drv inject)"; then ok "④c symlink 部署形态定位真身兄弟 policy.md（注入语义同直引）"; else bad "④c: $out"; fi

if bun run "$SCRATCH/off.ts" >/dev/null 2>&1; then ok "③ kill switch POLICY_INJECT_OFF=1 → 零 hook"; else bad "③ kill switch 失效"; fi

# 收尾守卫（回归钉）：仓内 policy.md 全程只读——任一场景误写仓内原件在此现形
if grep -qF "$POLICY_SENTENCE" "$ROOT/policy-inject/policy.md"; then
    ok "⑤ 仓内 policy.md 全程未动（读时读证走 scratch 副本）"
else
    bad "⑤ 仓内 policy.md 被自测改写（停手级：自测污染仓文件）"
fi

echo "----------------------------------------"
echo "pass=$PASS fail=$FAIL"
[ "$FAIL" -eq 0 ]
