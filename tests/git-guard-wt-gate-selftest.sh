#!/usr/bin/env bash
# git-guard-wt-gate-selftest.sh — 主仓直改兜底闸（worktree 零容忍第二反射腿）自检
# A1 trivial 放行；A2 双文件超限拦＋拒因含命名公式与 GIT_GUARD_WT_GATE_OFF；A3 真链接
# worktree 放行；A4 GIT_GUARD_WT_GATE_OFF=1 放行且其余腿仍拦；A5 自噪声路径放行；A6
# unborn HEAD 不抛错按 porcelain 计；A7 commit 面矩阵（staged/空 staged/one-shot/-am/
# --include/pathspec/git -C 锚/squash 在途，含终闸 F1F2 回归）；A8 跨仓拦；A9 回归
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLUGIN="${GIT_GUARD_PLUGIN:-$ROOT/git-guard/adapters/opencode/git-guard.ts}"
command -v bun >/dev/null 2>&1 || { echo "git-guard-wt-gate-selftest: bun unavailable, abort"; exit 127; }
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/git-guard-wt-gate.XXXXXX")"
trap 'rm -rf "$SCRATCH"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "ok: $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL: $1"; }
mkrepo() { # mkrepo <dir>：初始提交（tracked.txt），保证 HEAD 存在
  git init -q "$1" && git -C "$1" config user.email t@t && git -C "$1" config user.name t
  echo base > "$1/tracked.txt" && git -C "$1" add tracked.txt && git -C "$1" commit -q -m "chore: init"
}

# ---- 夹具（全静态，断言态不依赖进程内时序）----
MAIN1="$SCRATCH/main1"; mkrepo "$MAIN1"; echo more >> "$MAIN1/tracked.txt"  # A1：恰 1 脏文件（1 行）
MAIN2="$SCRATCH/main2"; mkrepo "$MAIN2"; echo more >> "$MAIN2/tracked.txt"; echo two > "$MAIN2/second.txt"  # A2/A5/A7：超限
mkdir -p "$MAIN2/.review-loop" "$MAIN2/.agent-experiences"
echo e > "$MAIN2/.review-loop/e.md"; echo x > "$MAIN2/.agent-experiences/x.md"
echo p1 > "$MAIN2/p1.txt"; echo p2 > "$MAIN2/p2.txt"; git -C "$MAIN2" add p1.txt p2.txt  # staged 2 供 -C 形态
MAIN3="$SCRATCH/main3"; mkrepo "$MAIN3"  # A3：真链接 worktree 内 2 脏文件 → 恒放行
WT3="$SCRATCH/main3__wt-feat-x__01010101"; git -C "$MAIN3" worktree add "$WT3" -b wt/x -q
echo w1 > "$WT3/w1.txt"; echo w2 > "$WT3/w2.txt"
UNB1="$SCRATCH/unborn1"; git init -q "$UNB1"; echo a > "$UNB1/f1.txt"  # A6a：unborn＋1 untracked（1 行）
UNB2="$SCRATCH/unborn2"; git init -q "$UNB2"; echo a > "$UNB2/f1.txt"; echo b > "$UNB2/f2.txt"  # A6b：2 untracked
CF1="$SCRATCH/cf1"; mkrepo "$CF1"; echo s1 > "$CF1/s1.txt"; echo s2 > "$CF1/s2.txt"; git -C "$CF1" add s1.txt s2.txt  # staged 2
CF2="$SCRATCH/cf2"; mkrepo "$CF2"  # 空 staged/trivial 仓
CF3="$SCRATCH/cf3"; mkrepo "$CF3"; echo u1 > "$CF3/u1.txt"; echo u2 > "$CF3/u2.txt"  # one-shot：2 untracked 超限
CF4="$SCRATCH/cf4"; mkrepo "$CF4"  # one-shot：净仓
CF5="$SCRATCH/cf5"; mkrepo "$CF5"; echo s > "$CF5/f2.txt"; git -C "$CF5" add f2.txt; git -C "$CF5" commit -q -m "chore: f2"
echo m1 >> "$CF5/tracked.txt"; echo m2 >> "$CF5/f2.txt"  # commit -am：2 tracked 脏
CF6="$SCRATCH/cf6"; mkrepo "$CF6"; echo s > "$CF6/f2.txt"; git -C "$CF6" add f2.txt; git -C "$CF6" commit -q -m "chore: f2"
echo m1 >> "$CF6/tracked.txt"; echo m2 >> "$CF6/f2.txt"  # pathspec/-q -am/--include：2 tracked 脏
CF7="$SCRATCH/cf7"; mkrepo "$CF7"; git -C "$CF7" checkout -q -b wt/y; echo y1 > "$CF7/y1.txt"; echo y2 > "$CF7/y2.txt"
git -C "$CF7" add y1.txt y2.txt; git -C "$CF7" commit -q -m "feat: y"
(git -C "$CF7" checkout -q master 2>/dev/null || git -C "$CF7" checkout -q main); git -C "$CF7" merge --squash wt/y -q  # squash 在途
B8="$SCRATCH/repob"; mkrepo "$B8"; echo more >> "$B8/tracked.txt"; echo two > "$B8/two.txt"  # A8：B 超（2 脏）
C8="$SCRATCH/repoc"; mkrepo "$C8"  # A8：C 净

if git -C "$WT3" rev-parse --git-dir | grep -q "/.git/worktrees/"; then ok "fixture: worktree git-dir 判定（spec item 3）"
else bad "fixture: WT3 不是真链接 worktree（git-dir 无 /.git/worktrees/）"; fi

cat > "$SCRATCH/wtg.ts" <<EOF
let cb: any = null;
let sess = "";
const ctx: any = { tool: { hook: (ev: string, f: any) => { if (ev === "execute.before") cb = f; } },
  session: { get: async () => ({ parentID: null, location: { directory: sess } }) },
  event: { subscribe: async function* () { return; } } };
const m = await import("$PLUGIN"); const cleanup = m.default.setup(ctx);
if (typeof cb !== "function") { console.error("hook not registered"); process.exit(1); }
const want = async (tag: string, allow: boolean, tool: string, input: any, must: string[] = ["GIT_GUARD_WT_GATE_OFF"]) => {
  try { await cb({ tool, sessionID: "ses_wtg", input }); if (allow) { console.log("PASS " + tag); return; } console.error("NOT-GATED " + tag); process.exit(3); }
  catch (e: any) {
    const msg = String(e?.message);
    if (allow) { console.error("FALSE-BLOCK " + tag + ": " + msg); process.exit(2); }
    for (const s of ["[git-guard]", ...must]) if (!msg.includes(s)) { console.error("BAD-DENY " + tag + " lacks '" + s + "': " + msg); process.exit(4); }
    console.log("PASS " + tag);
  }
};
await want("A1 trivial-edit", true, "edit", { path: "$MAIN1/tracked.txt" });
await want("A2 over-limit-edit", false, "edit", { path: "$MAIN2/tracked.txt" }, ["__wt-", "GIT_GUARD_WT_GATE_OFF", "全仓脏集"]);
await want("A2 over-limit-write", false, "write", { path: "$MAIN2/new.txt", content: "x" }, ["__wt-", "GIT_GUARD_WT_GATE_OFF"]);
await want("A5 noise .review-loop", true, "edit", { path: "$MAIN2/.review-loop/e.md" });
await want("A5 noise .agent-experiences", true, "edit", { path: "$MAIN2/.agent-experiences/x.md" });
sess = "$WT3";
await want("A3 worktree-env edit", true, "edit", { path: "w1.txt" });
await want("A8 batch-edit any-over", false, "batch_edit", { edits: [{ path: "$C8/tracked.txt" }, { path: "$B8/tracked.txt" }] });
await want("A8 batch-edit both-trivial", true, "batch_edit", { edits: [{ path: "$C8/tracked.txt" }, { path: "$C8/tracked2.txt" }] });
// A7 commit 面矩阵：[tag, 是否放行, sess, command]；含终闸 A/B/C 册 F1/F2 回归
const A7: Array<[string, boolean, string, string]> = [
  ["commit staged-over", false, "$CF1", 'git commit -m "chore: stage two"'],
  ["commit empty-staged", true, "$CF2", 'git commit -m "chore: nothing"'],
  ["commit one-shot add", false, "$CF3", 'git add . && git commit -m "chore: one shot"'],
  ["commit one-shot trivial", true, "$CF4", 'git add tracked.txt && git commit -m "chore: one trivial"'],
  ["commit -am implicit", false, "$CF5", 'git commit -am "chore: amend all"'],
  ["commit pathspec-over", false, "$CF6", 'git commit -m "chore: pathspec bypass" tracked.txt f2.txt'],
  ["commit pathspec-clean", true, "$CF2", 'git commit -m "chore: pathspec clean" tracked.txt'],
  ["commit sep-flags", false, "$CF6", 'git commit -q -am "chore: quiet amend"'],
  ["commit include-flag", false, "$CF6", 'git commit --include=tracked.txt -m "chore: inc"'],
  ["commit -C form", false, "$WT3", 'git -C "$MAIN2" commit -m "chore: cc form"'],
  ["commit -C clean", true, "$WT3", 'git -C "$C8" commit -m "chore: cc clean"'],
  ["commit squash-inflight", true, "$CF7", 'git commit -m "feat: squash y"'],
];
for (const [tag, allow, s, c] of A7) { sess = s; await want("A7 " + tag, allow, "bash", { command: c }); }
sess = "$UNB1";
await want("A6 unborn trivial", true, "edit", { path: "f1.txt" });
sess = "$UNB2";
await want("A6 unborn over-limit", false, "edit", { path: "f2.txt" });
cleanup();
console.log("wtg-ok");
EOF
if out="$(bun run "$SCRATCH/wtg.ts" 2>&1)"; then
  n=$(echo "$out" | grep -c "^PASS ")  # 聚合断言：22 全 PASS＋收尾标（任一失败即非零退出回显细节）
  if [ "$n" -eq 22 ] && echo "$out" | grep -q "wtg-ok" && ! echo "$out" | grep -qE "FALSE-BLOCK|NOT-GATED|BAD-DENY"; then
    ok "行为矩阵 22 断言全绿（A1 trivial／A2 超限拒因／A3 真链接 worktree／A5 自噪声／A6 unborn／A7 commit 面矩阵含终闸 A/B/C 册 F1F2 回归／A8 跨仓）"
  else
    bad "行为矩阵断言数或状态异常（n=$n）: $out"
  fi
else
  bad "行为断言失败: $out"
fi

# A4：独立开关——本腿 OFF 放行超限脏仓，其余腿不受影响
cat > "$SCRATCH/wtg-off.ts" <<EOF
let cb: any = null;
const ctx: any = { tool: { hook: (ev: string, f: any) => { if (ev === "execute.before") cb = f; } },
  session: { get: async () => ({ parentID: null, location: { directory: "$MAIN2" } }) },
  event: { subscribe: async function* () { return; } } };
const m = await import("$PLUGIN"); const cleanup = m.default.setup(ctx);
try { await cb({ tool: "edit", sessionID: "s", input: { path: "$MAIN2/tracked.txt" } }); console.log("PASS A4 edit-allowed"); }
catch (e: any) { console.error("FALSE-BLOCK A4: " + e?.message); process.exit(2); }
try { await cb({ tool: "bash", sessionID: "s", input: { command: "git merge x" } }); console.error("NOT-GATED A4 merge"); process.exit(3); }
catch (e: any) { if (!String(e?.message).includes("[git-guard]")) { console.error("BAD A4: " + e?.message); process.exit(4); } console.log("PASS A4 merge-still-gated"); }
cleanup();
EOF
if out="$(GIT_GUARD_WT_GATE_OFF=1 bun run "$SCRATCH/wtg-off.ts" 2>&1)"; then
  if echo "$out" | grep -q "PASS A4 edit-allowed" && echo "$out" | grep -q "PASS A4 merge-still-gated"; then
    ok "A4 GIT_GUARD_WT_GATE_OFF=1 本腿放行且线性历史腿仍拦（独立开关）"
  else
    bad "A4 断言异常: $out"
  fi
else
  bad "A4 运行失败: $out"
fi

# A9：既有四腿回归
if out9="$(bash "$ROOT/tests/git-guard-selftest.sh" 2>&1)"; then
  ok "A9 既有 git-guard-selftest.sh 全绿（回归）"
else
  bad "A9 回归破: $out9"
fi

echo "----------------------------------------"
[ "$FAIL" -eq 0 ] && echo "all $PASS cases passed" || { echo "pass=$PASS fail=$FAIL"; exit 1; }
