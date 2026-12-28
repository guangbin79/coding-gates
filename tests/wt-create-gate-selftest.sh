#!/usr/bin/env bash
# wt-create-gate-selftest.sh — git-guard worktree_create 工具腿语义翻转自检（v2.7，2026-12-24）
# A1 合规 name 放行（base 现行拦断言被 tool 早退吞成 no-op 放行一切 → 本文件拦用例 base 红＝判别力）；
# A2 非公式非编码 name 拦＋拒因含 __wt- 双形态关键字；A2d 编码名放行（v2.9 T1 accept 集扩展，
# strategy 代铸）；A3 缺 name 拦；A4 变量间接拦＋公式＋shell 双出路；A5 同判性（公式 name 两面一致；
# 编码名两面有意分叉——工具面放行走 strategy，shell 面拒——双出路教学覆盖）；A6 工具面合规调用
# janitor 入册（F1①）＋F6 allow 留痕；A7 共享谓词禁空白两面部拒；A8 既有两 selftest 回归
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLUGIN="${GIT_GUARD_PLUGIN:-$ROOT/git-guard/adapters/opencode/git-guard.ts}"
command -v bun >/dev/null 2>&1 || {
    echo "wt-create-gate-selftest: bun unavailable, abort"; exit 127
}
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/wt-create-gate.XXXXXX")"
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

MAIN="$SCRATCH/main"
git init -q "$MAIN" && git -C "$MAIN" config user.email t@t && git -C "$MAIN" config user.name t
echo base >"$MAIN/tracked.txt" && git -C "$MAIN" add tracked.txt && git -C "$MAIN" commit -q -m "chore: init"
OKNAME="main__wt-feat-a__01010101"
# A6 专用：与 A5 shell 面注册路径区分＋4 位随机后缀（合规公式 [-4位随机]）运行唯一——
# guard-debug.log 持久共享不截断，固定名会让 F6 断言被上次运行的陈旧行假绿
TNAME="main__wt-tool6__02020202-$(printf '%04x' $((RANDOM % 65536)))"

cat >"$SCRATCH/wtc.ts" <<EOF
let cb: any = null;
const ctx: any = { tool: { hook: (ev: string, f: any) => { if (ev === "execute.before") cb = f; } },
  session: { get: async () => ({ parentID: null, location: { directory: "$MAIN" } }) },
  event: { subscribe: async function* () { return; } } };
const m = await import("$PLUGIN"); const cleanup = m.default.setup(ctx);
if (typeof cb !== "function") { console.error("hook not registered"); process.exit(1); }
const want = async (tag: string, allow: boolean, tool: string, input: any, must: string[] = ["[git-guard]", "__wt-"]) => {
  try { await cb({ tool, sessionID: "ses_wtc", input }); if (allow) { console.log("PASS " + tag); return; } console.error("NOT-GATED " + tag); process.exit(3); }
  catch (e: any) {
    const msg = String(e?.message);
    if (allow) { console.error("FALSE-BLOCK " + tag + ": " + msg); process.exit(2); }
    for (const s of must) if (!msg.includes(s)) { console.error("BAD-DENY " + tag + " lacks '" + s + "': " + msg); process.exit(4); }
    console.log("PASS " + tag);
  }
};
const create = (name: string) => ({ code: 'await tools.opencode.worktree_create({ name: "' + name + '" })' });
await want("A1 compliant-allow", true, "execute", create("$OKNAME"));
await want("A2 non-formula-no-dash", false, "execute", create("plainbranch"));
await want("A2d encoding-allow", true, "execute", create("my-feature-branch")); // v2.9 编码名放行（strategy 代铸，jsonl 入册）
await want("A2b pure-mention", false, "execute", { code: "// worktree_create 由守卫管辖，落位见 docs" });
await want("A2c multi-call-allow", true, "execute", { code: 'await tools.opencode.worktree_create({ name: "main__wt-m1__04040404" }); await tools.opencode.worktree_create({ name: "main__wt-m2__04040404-aaaa" })' });
await want("A3 missing-name", false, "execute", { code: "await tools.opencode.worktree_create({})" });
await want("A4 indirect", false, "execute", { code: "const n = branchName(); await tools.opencode.worktree_create({ name: n })" }, ["[git-guard]", "__wt-", "shell"]);
await want("A6 tool-register", true, "execute", create("$TNAME"));
await want("A5 tool-compliant", true, "execute", create("$OKNAME"));
await want("A5 shell-compliant", true, "bash", { command: "git worktree add ../$OKNAME -b wt/a5" });
await want("A5 tool-bad", false, "execute", create("plainbranch"));
await want("A5 shell-bad", false, "bash", { command: "git worktree add ../plainbranch" });
await want("A7 tool-whitespace", false, "execute", create("main__wt-a b__12345678"));
await want("A7 shell-whitespace", false, "bash", { command: "git worktree add ../main__wt-a b__12345678" });  // 结构性：空白名在 shell 面被分词，拒因走公式分支——禁空白的谓词判别力在工具面（wtNameOk 直判）
cleanup();
console.log("wtc-ok");
EOF
if out="$(WT_STRATEGY_TS="$PLUGIN" bun run "$SCRATCH/wtc.ts" 2>&1)"; then
    n=$(echo "$out" | grep -c "^PASS ") # 聚合断言：14 全 PASS＋收尾标（任一失败即非零退出回显细节）
    if [ "$n" -eq 14 ] && echo "$out" | grep -q "wtc-ok" && ! echo "$out" | grep -qE "FALSE-BLOCK|NOT-GATED|BAD-DENY"; then
        ok "行为矩阵 14 断言全绿（A1 合规放行／A2 非公式非编码＋A2b 纯提及／A2c 多调用点／A2d 编码名放行／A3 缺 name／A4 间接双出路／A5 同判性／A6 入册放行／A7 禁空白两面部拒）"
    else
        bad "行为矩阵断言数或状态异常（n=$n）: $out"
    fi
else
    bad "行为断言失败: $out"
fi

# A6（续）＋F6：工具面注册态落盘可观测——janitor 入册含落位路径（主仓父目录/name）＋allow 留痕。
# 期望路径取 MAIN 物理路径（git rev-parse 回报 getcwd 物理形态，TMPDIR 含 symlink 平台上逻辑路径会假红）
LOG="${TMPDIR:-/tmp}/opencode/git-guard/guard-debug.log"
WTPARENT="$(dirname "$(cd "$MAIN" && pwd -P)")"
if [ ! -f "$LOG" ]; then
    bad "A6 日志文件不存在: $LOG（logF 落盘链路断，勿与条目缺失混谈）"
elif grep -q "janitor registered (v2.7-tool) $WTPARENT/$TNAME " "$LOG" && grep -q "native worktree_create allowed names=$TNAME sid=" "$LOG"; then
    ok "A6 工具面合规调用 janitor 入册含落位路径（F1①）＋F6 allow 留痕"
else
    bad "A6 注册态/留痕缺失（janitor registered $TNAME 或 allowed names 未落盘）"
fi

# A8：既有两 selftest 回归
for t in git-guard-selftest git-guard-wt-gate-selftest; do
    if out8="$(bash "$ROOT/tests/$t.sh" 2>&1)"; then
        ok "A8 回归 $t.sh 全绿"
    else
        bad "A8 回归破 $t.sh: $out8"
    fi
done

echo "----------------------------------------"
[ "$FAIL" -eq 0 ] && echo "all $PASS cases passed" || {
    echo "pass=$PASS fail=$FAIL"; exit 1
}
