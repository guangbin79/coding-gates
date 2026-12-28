#!/usr/bin/env bash
# wt-strategy-selftest.sh — gy-worktree-strategy 插件 e2e 自检（T3，2026-12-24）
# A1 编码名→公式名落盘同级父目录＋连字符后缀在场（形状夹具 wt-name-cases.tsv 共读，F7）
# A2 公式名直传（缺 4hex 后缀自动补）　A3 sanitize＋梯③垃圾全拒（../、/、空白、超长、refname 禁字）
# A4 撞名重掷 ≤3（WT_FAMILY_HEX 测试缝确定性钉）→耗尽 OperationError
# A5 remove：自有实删＋tombstone／带外已删 no-op＋tombstone／非自有 OperationError／未带 force 请求 force
# A6 list 只报自有树＋roots（bash 形态树不认领）＋带外清除过滤
# A7 jsonl 双向（create/remove 行）＋git-guard janitor 读端容忍撕裂尾行并代清合格树
# A8 gate T1 修订验证：接受编码名、拒垃圾
# A9 canonical 边界挂账（worktree env 会话取主仓 strategy）：需主仓部署＋真 serve——goal 预算裁决砍，
#    升级探针时按可行性报告配方第 3 步补测
# A10 既有 selftest 回归全绿
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLUGIN="$ROOT/gy-worktree-strategy/gy-worktree-strategy.ts"
GUARD="${GIT_GUARD_PLUGIN:-$ROOT/git-guard/adapters/opencode/git-guard.ts}"
FIXTURE="$ROOT/tests/wt-name-cases.tsv"
command -v bun >/dev/null 2>&1 || {
    echo "wt-strategy-selftest: bun unavailable, abort"; exit 127
}
command -v git >/dev/null 2>&1 || {
    echo "wt-strategy-selftest: git unavailable, abort"; exit 127
}
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/wt-strategy-selftest.XXXXXX")"
REG="$SCRATCH/wt-family-registry.jsonl"
trap 'rm -rf "$SCRATCH"' EXIT
PASS=0
FAIL=0
export WT_FAMILY_REGISTRY="$REG" # 所有 bun 驱动统一隔离（真册零触碰）
ok() {
    PASS=$((PASS + 1))
    echo "ok: $1"
}
bad() {
    FAIL=$((FAIL + 1))
    echo "FAIL: $1"
}
MAIN="$SCRATCH/wtstrat" # 仓名入公式前缀，与占位符替换一致
git init -q "$MAIN" && git -C "$MAIN" config user.email t@t && git -C "$MAIN" config user.name t
echo base >"$MAIN/tracked.txt" && git -C "$MAIN" add tracked.txt && git -C "$MAIN" commit -q -m "chore: init"
WTPARENT="$(dirname "$(cd "$MAIN" && pwd -P)")" # 物理路径：git 回报物理 getcwd（symlink 平台防假红）

# ---- 驱动骨架：import 插件→mock ctx 捕获 definition→逐用例 assert，FAIL 即非零退出 ----
cat >"$SCRATCH/wts.ts" <<'EOF'
const defs: any[] = [];
const ctx: any = { worktree: { transform: (fn: any) => fn({ add: (d: any) => defs.push(d) }) } };
const m = await import(process.env.PLUGIN!);
m.default.setup(ctx);
const def = defs.find((d) => d.id === "family");
if (!def) { console.error("strategy not registered"); process.exit(1); }
export const gt = async (args: string[], cwd: string) =>
  new Promise<string | null>((res) => require("node:child_process").execFile("git", ["-C", cwd, ...args], { timeout: 10_000 }, (e: any, o: any) => res(e ? null : String(o ?? ""))));
export const die = (tag: string, msg: string) => { console.error(`${tag}: ${msg}`); process.exit(2); };
export const pass = (tag: string, extra = "") => console.log(`PASS ${tag}${extra ? " " + extra : ""}`);
export { def, ctx, m };
EOF

# ---- A1/A2/A3：编码→公式＋公式直传＋sanitize 全拒（夹具消费）----
cat >"$SCRATCH/a1a3.ts" <<'EOF'
const { def, gt, die, pass } = await import(process.env.WTS!);
const P = process.env.PARENT!, MAIN = process.env.MAIN!, KW = "__wt-";
const rows = require("node:fs").readFileSync(process.env.FIXTURE!, "utf8").split("\n")
  .map((l: string) => l.split("\t")).filter((c: string[]) => c.length >= 3 && !c[0].startsWith("#") && c[0].trim());
const created: string[] = [];
const okCreate = async (tag: string, sug: string, re: string) => {
  try {
    const r = await def.create({ sourceDirectory: MAIN, directory: sug });
    const dir = r?.directory || "";
    const base = dir.startsWith(P + "/") ? dir.slice(P.length + 1) : die(tag, `落位非同级父目录: ${dir}`);
    if (!new RegExp(re).test(base)) die(tag, `形状异常: ${base} expect=${re}`);
    if (!require("node:fs").existsSync(dir)) die(tag, `落盘缺席: ${dir}`);
    created.push(dir); pass(tag, dir);
  } catch (e: any) { die("FALSE-REJECT " + tag, e?.message); }
};
const reject = async (tag: string, sug: string) => {
  try { await def.create({ sourceDirectory: MAIN, directory: sug }); die("NOT-REJECTED " + tag, sug); }
  catch (e: any) { if (!String(e?.message).includes(KW)) die("BAD-DENY " + tag, e?.message); pass(tag); }
};
for (const [input, verdict, expect] of rows) {
  if (verdict === "ok") await okCreate(`A1 encoding ${input}`, `${P}/${input}`, expect.replace(/REPO/g, "wtstrat"));
  else await reject(`A3 encoding ${input}`, `${P}/${input}`); // reject 行全走梯③/sanitize（encodingOf 前置同谓词）
}
await okCreate("A2 formula-no-suffix", `${P}/wtstrat__wt-a2-b2__01020304`, "^wtstrat__wt-a2-b2__01020304-[0-9a-f]{4}$");
await reject("A3 formula-ws", `${P}/wtstrat__wt-a b__12345678`);
await reject("A3 formula-slash", `${P}/wtstrat__wt-a/b__12345678`);
await reject("A3 formula-long", `${P}/wtstrat__wt-${"x".repeat(300)}__12345678`);
for (const c of created) console.log(`created:${c}`);
EOF
if out="$(PLUGIN="$PLUGIN" WTS="$SCRATCH/wts.ts" FIXTURE="$FIXTURE" PARENT="$WTPARENT" MAIN="$MAIN" bun run "$SCRATCH/a1a3.ts" 2>&1)" &&
    [ "$(echo "$out" | grep -c '^PASS ')" -eq 13 ]; then
    ok "A1/A2/A3 编码名→公式名落盘同级父目录（夹具 ok 行）＋公式缺后缀自动补＋sanitize/梯③ 全拒（夹具 reject 行＋公式侧空白/斜杠/超长）"
else
    bad "A1/A2/A3 断言异常: $out"
fi
mapfile -t CREATED < <(echo "$out" | grep '^created:' | cut -d: -f2-)
C1="${CREATED[0]:-}" C2="${CREATED[1]:-}" C3="${CREATED[3]:-}" # [3]=A2 公式树（0-2 为 A1 三棵）
# 夹具形状契约守卫（ocr r2）：ok 行≠3 时位置索引静默错位——响亮失败防 C3 空值退化成根目录写
if [ "${#CREATED[@]}" -ne 4 ] || [ -z "$C1" ] || [ -z "$C2" ] || [ -z "$C3" ]; then
    bad "夹具形状契约破：created 行数 ${#CREATED[@]}≠4（wt-name-cases.tsv ok 行应为 3＋A2 公式树）"; exit 1
fi

# ---- A4：撞名重掷（WT_FAMILY_HEX 测试缝确定性钉：逗号列循环消费；MODE=exhaust 为耗尽形态）；
# 用公式直传形态（固定 8 位戳）——编码路径的 stamp() 现取值遇分钟界会与预置目录错位（抖动假红）----
cat >"$SCRATCH/a4.ts" <<'EOF'
const { def, die, pass, gt } = await import(process.env.WTS!);
try {
  const r = await def.create({ sourceDirectory: process.env.MAIN, directory: process.env.PARENT + "/" + process.env.SUG });
  const dir = r?.directory || "";
  if (process.env.MODE === "exhaust") die("NOT-REJECTED A4 exhaust", "耗尽未拒");
  if (!dir.endsWith("-" + process.env.WANT)) die("A4 reroll", "落点非重掷值: " + dir);
  if (!require("node:fs").existsSync(dir)) die("A4 reroll", "落盘缺席: " + dir);
  // 终闸 B2 回归：分支随名同掷——重掷目录名必须查得回同名分支
  if ((await gt(["rev-parse", "-q", "--verify", "refs/heads/" + require("node:path").basename(dir)], process.env.MAIN)) === null) die("A4 reroll", "目录名≠分支名: " + dir);
  pass("A4 reroll", dir);
} catch (e: any) {
  if (process.env.MODE === "exhaust") { if (!String(e?.message).includes("撞名自愈失败")) die("BAD-DENY A4 exhaust", e?.message); pass("A4 exhaust"); }
  else die("FALSE-REJECT A4 reroll", e?.message);
}
EOF
mkdir -p "$WTPARENT/wtstrat__wt-a4-b4__01020304-abcd" # 占位：初掷 abcd 必撞（公式直传，戳固定零抖动）
if out="$(PLUGIN="$PLUGIN" WTS="$SCRATCH/wts.ts" SUG="wtstrat__wt-a4-b4__01020304" WANT="ff01" PARENT="$WTPARENT" MAIN="$MAIN" WT_FAMILY_HEX="abcd,ff01" bun run "$SCRATCH/a4.ts" 2>&1)" && echo "$out" | grep -q "^PASS A4 reroll "; then
    ok "A4 撞名重掷：初掷 abcd 撞预置目录→重掷 ff01 成功"
else
    bad "A4 撞名重掷异常: $out"
fi
A4PATH="$WTPARENT/wtstrat__wt-a4-b4__01020304-ff01" # 重掷值确定＝单点断言
[ -d "$A4PATH" ] || A4PATH=""
mkdir -p "$WTPARENT/wtstrat__wt-a4x-b4x__01020304-cafe" # 恒撞：4 掷全 cafe
if out="$(PLUGIN="$PLUGIN" WTS="$SCRATCH/wts.ts" SUG="wtstrat__wt-a4x-b4x__01020304" MODE="exhaust" PARENT="$WTPARENT" MAIN="$MAIN" WT_FAMILY_HEX="cafe" bun run "$SCRATCH/a4.ts" 2>&1)" && echo "$out" | grep -q "^PASS A4 exhaust"; then
    ok "A4 重掷耗尽（初掷＋3 均 cafe 撞）→OperationError 撞名自愈失败"
else
    bad "A4 耗尽断言异常: $out"
fi

# ---- A5/A6：remove 幂等三态＋force 请求＋list 自有过滤 ----
BTREE="$WTPARENT/wtstrat__wt-bash-x__01010101" # bash 形态树（janitor/agora 域，strategy 不认领）
git -C "$MAIN" worktree add "$BTREE" -b bashx -q
rm -rf "$C2"                # 带外清除（janitor 语义前置态）
echo dirty >"$C3/dirty.txt" # C3 树未净：无 force 应拒（请求 force）
cat >"$SCRATCH/a5a6.ts" <<'EOF'
const { def, gt, die, pass } = await import(process.env.WTS!);
const MAIN = process.env.MAIN!;
const C1 = process.env.C1!, C2 = process.env.C2!, C3 = process.env.C3!, BTREE = process.env.BTREE!, A4 = process.env.A4PATH!;
const brGone = async (dir: string) => (await gt(["rev-parse", "-q", "--verify", "refs/heads/" + require("node:path").basename(dir)], MAIN)) === null;
await def.remove({ directory: C1, force: true });
if (require("node:fs").existsSync(C1) || !(await brGone(C1))) die("A5 own-remove", "目录或分支未清");
pass("A5 own-remove");
try { await def.remove({ directory: BTREE, force: true }); die("NOT-REJECTED A5 non-own", BTREE); }
catch (e: any) { if (!String(e?.message).includes("非本 strategy 登记树")) die("BAD-DENY A5 non-own", e?.message); pass("A5 non-own"); }
await def.remove({ directory: C2 }); // 已删 no-op：不抛即过，tombstone 由 bash 断言
pass("A5 out-of-band noop");
try { await def.remove({ directory: C3 }); die("NOT-REJECTED A5 need-force", C3); }
catch (e: any) { if (!String(e?.message).includes("force")) die("BAD-DENY A5 need-force", e?.message); pass("A5 need-force"); }
await def.remove({ directory: C3, force: true });
if (require("node:fs").existsSync(C3) || !(await brGone(C3))) die("A5 force-remove", "目录或分支未清");
pass("A5 force-remove");
const list = await def.list(MAIN);
const dirs = list.map((x: any) => x.directory);
const has = (d: string) => dirs.includes(d);
if (!list.some((x: any) => x.directory === MAIN && x.type === "root")) die("A6 list", "root 项缺席");
if (!has(A4) || !list.find((x: any) => x.directory === A4 && x.type === "worktree")) die("A6 list", "自有树未报: " + JSON.stringify(dirs));
if (has(C1) || has(C2) || has(C3) || has(BTREE)) die("A6 list", "已删/非自有混入: " + JSON.stringify(dirs));
pass("A6 list", `${dirs.length} 项`);
EOF
if out="$(PLUGIN="$PLUGIN" WTS="$SCRATCH/wts.ts" PARENT="$WTPARENT" MAIN="$MAIN" \
    C1="$C1" C2="$C2" C3="$C3" BTREE="$BTREE" A4PATH="$A4PATH" bun run "$SCRATCH/a5a6.ts" 2>&1)" &&
    [ "$(echo "$out" | grep -c '^PASS ')" -eq 6 ]; then
    ok "A5/A6 remove 三态（自有实删＋tombstone／带外已删 no-op／非自有拒）＋force 请求＋list 只报自有树＋roots（bash 树不认领、带外过滤）"
else
    bad "A5/A6 断言异常: $out"
fi

# ---- A7：jsonl 双向＋janitor 读端（撕裂尾行容忍＋代清合格树）----
n_create="$(grep -c '"op":"create"' "$REG")"
n_tomb="$(grep -c '"op":"tombstone"' "$REG")"
if grep -qF "$C1" "$REG" && [ "$n_create" -eq 5 ] && [ "$n_tomb" -eq 3 ]; then
    ok "A7 jsonl 双向：create 5 行（A1×3＋A2＋A4）／tombstone 3 行（C1/C2/C3）齐"
else
    bad "A7 jsonl 行数异常: create=$n_create tomb=$n_tomb expect 5/3"
fi
SWPTREE="$WTPARENT/wtstrat__wt-swp-a__01010101"
git -C "$MAIN" worktree add "$SWPTREE" -b wtstrat__wt-swp-a__01010101 -q # 合格树：净且==主干 HEAD
DTTREE="$WTPARENT/wtstrat__wt-swp-b__01010101"
git -C "$MAIN" worktree add "$DTTREE" -b wtstrat__wt-swp-b__01010101 -q
git -C "$DTTREE" checkout -q --detach && echo dirty >"$DTTREE/dirty.txt" # detached＋脏：终闸 B1 数据销毁回归（sweep 必 keep）
REG2="$SCRATCH/registry2.jsonl"
printf '{"v":1,"op":"create","path":"%s","root":"%s","branch":"wtstrat__wt-swp-a__01010101","ts":%s}\n{"v":1,"op":"create","path":"%s","root":"%s","branch":"wtstrat__wt-swp-b__01010101","ts":%s}\n{"v":1,"op":"cre' \
    "$SWPTREE" "$MAIN" "$(($(date +%s%3N) - 700000))" "$DTTREE" "$MAIN" "$(($(date +%s%3N) - 700000))" >"$REG2" # 末行撕裂（O_APPEND 交错模拟）
cat >"$SCRATCH/sweep.ts" <<'EOF'
const hooks: any = {};
const ctx: any = { tool: { hook: (ev: string, f: any) => { hooks[ev] = f; } },
  session: { get: async () => ({ parentID: null, location: { directory: process.env.MAIN } }) },
  event: { subscribe: async function* () { yield { type: "session.execution.succeeded", data: { sessionID: "ses_swp" } }; } } };
const m = await import(process.env.GUARD!);
const cleanup = m.default.setup(ctx);
await new Promise((r) => setTimeout(r, 6000)); // sweep 在 idle timer（GIT_GUARD_IDLE_MIN_S=0）异步跑
cleanup();
console.log("sweep-ok");
EOF
GIT_GUARD_IDLE_MIN_S=0 WT_FAMILY_REGISTRY="$REG2" GUARD="$GUARD" MAIN="$MAIN" bun run "$SCRATCH/sweep.ts" >"$SCRATCH/sweep.out" 2>&1 &
SWEEP_PID=$!
swept=0
for _ in $(seq 1 30); do
    [ ! -d "$SWPTREE" ] && swept=1 && break
    sleep 0.5
done
wait "$SWEEP_PID"
if [ "$swept" -eq 1 ] && ! git -C "$MAIN" rev-parse -q --verify "refs/heads/wtstrat__wt-swp-a__01010101" >/dev/null 2>&1 &&
    [ -d "$DTTREE" ] && [ -f "$DTTREE/dirty.txt" ] &&
    grep -q '"op":"tombstone"' "$REG2" && grep -q '^{"v":1,"op":"cre' "$REG2"; then
    ok "A7 janitor 读端：撕裂尾行容忍＋10min 龄合格树代清（目录/分支清＋tombstone 回写）＋detached 脏树 keep（B1 回归）"
else
    bad "A7 sweep 断言异常: swept=$swept $(cat "$SCRATCH/sweep.out")"
fi

# ---- A8：git-guard T1 修订（接受编码名、拒垃圾）----
cat >"$SCRATCH/gate.ts" <<'EOF'
let cb: any = null;
const ctx: any = { tool: { hook: (ev: string, f: any) => { if (ev === "execute.before") cb = f; } },
  session: { get: async () => ({ parentID: null, location: { directory: process.env.MAIN } }) },
  event: { subscribe: async function* () { return; } } };
const m = await import(process.env.GUARD!);
const cleanup = m.default.setup(ctx); // 事件循环 setTimeout 链须显式收口，否则 bun 不退出（v5b 卡死实证）
const want = async (tag: string, allow: boolean, name: string) => {
  const input = { code: 'await tools.opencode.worktree_create({ name: "' + name + '" })' };
  try { await cb({ tool: "execute", sessionID: "ses_gate", input }); if (allow) { console.log("PASS " + tag); return; } console.error("NOT-GATED " + tag); process.exit(2); }
  catch (e: any) {
    if (allow) { console.error("FALSE-BLOCK " + tag + ": " + e?.message); process.exit(3); }
    if (!String(e?.message).includes("__wt-")) { console.error("BAD-DENY " + tag + ": " + e?.message); process.exit(4); }
    console.log("PASS " + tag);
  }
};
if (process.env.MODE === "no-strategy") { // W1 安全回退回归（终闸 A1/OCR-12）：探针不指向插件→编码名拦回公式教学
  await want("A8b no-strategy-encoding-deny", false, "fix-login");
  await want("A8b no-strategy-formula-allow", true, "wtstrat__wt-a8__12345678");
  cleanup(); console.log("gate-ok"); process.exit(0);
}
await want("A8 encoding-allow", true, "fix-login");
await want("A8 formula-allow", true, "wtstrat__wt-a8__12345678");
await want("A8 no-dash-deny", false, "plainbranch");
await want("A8 slash-deny", false, "a/b-c");
cleanup();
console.log("gate-ok");
EOF
if out="$(WT_STRATEGY_TS="$PLUGIN" PLUGIN="$PLUGIN" GUARD="$GUARD" MAIN="$MAIN" bun run "$SCRATCH/gate.ts" 2>&1)" &&
    [ "$(echo "$out" | grep -c '^PASS ')" -eq 4 ] && echo "$out" | grep -q "gate-ok"; then
    ok "A8 gate T1 修订：编码名与公式名放行／无 dash 与带斜杠垃圾拒（双形态教学拒因）"
else
    bad "A8 gate 断言异常: $out"
fi
# A8b 前提钉死（ag-6b2cc04d 披露）：探针落空须显式构造——原依赖机器无 strategy 部署的环态，部署漂移（plugins 面 2026-12-24 14:24 挂载）即假红
if out="$(MODE="no-strategy" WT_STRATEGY_TS="$SCRATCH/absent-strategy.ts" PLUGIN="$PLUGIN" GUARD="$GUARD" MAIN="$MAIN" bun run "$SCRATCH/gate.ts" 2>&1)" &&
    [ "$(echo "$out" | grep -c '^PASS ')" -eq 2 ] && echo "$out" | grep -q "gate-ok"; then
    ok "A8b strategy 缺席回退（终闸 A1-W1）：探针落空→编码名拦回公式教学，公式名照常放行"
else
    bad "A8b 回退断言异常: $out"
fi
echo "note: A9 canonical 边界挂账（需主仓部署＋真 serve，goal 预算裁决砍，升级探针补）"

# ---- A10：既有 selftest 回归 ----
for t in git-guard-selftest git-guard-wt-gate-selftest wt-create-gate-selftest wt-new-selftest; do
    if out10="$(bash "$ROOT/tests/$t.sh" 2>&1)"; then
        ok "A10 回归 $t.sh 全绿"
    else
        bad "A10 回归破 $t.sh: $out10"
    fi
done

echo "----------------------------------------"
[ "$FAIL" -eq 0 ] && echo "all $PASS cases passed" || {
    echo "pass=$PASS fail=$FAIL"; exit 1
}
