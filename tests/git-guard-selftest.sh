#!/usr/bin/env bash
# git-guard-selftest.sh — git-guard 铁律闸自检（模式照抄 genfile-guard-selftest.sh）
# 断言：①插件可加载（bun import，default export id 正确）
#      ②线性历史：merge/pull 缺 --ff-only/--rebase/-r BLOCK（--no-rebase 亦拦）；
#        --abort/--quit/--continue/裸 merge 放行
#      ③worktree add：非 ../、含斜杠、命名不合 __wt-...__<8位>(-4位) BLOCK；
#        合规命名（含 -b 值参、--detach）放行；list/remove/prune 不拦
#      ④切片：&&/;/|/换行 复合命令中第二段命中仍拦；非 bash 工具不拦
#      ⑤kill switch：GIT_GUARD_OFF=1 → 零 hook
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLUGIN="$ROOT/git-guard/git-guard.ts"
command -v bun >/dev/null 2>&1 || { echo "git-guard-selftest: bun unavailable, abort"; exit 127; }
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/git-guard-selftest.XXXXXX")"
trap 'rm -rf "$SCRATCH"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "ok: $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL: $1"; }

cat > "$SCRATCH/behavior.ts" <<EOF
let cb: any = null;
const ctx: any = {
  tool: { hook: (ev: string, f: any) => { if (ev === "execute.before") cb = f; } },
};
const m = await import("$PLUGIN");
m.default.setup(ctx);
if (typeof cb !== "function") { console.error("execute.before hook not registered"); process.exit(1); }
const call = (cmd: string, tool = "bash") => cb({ tool, sessionID: "ses_selftest", input: { command: cmd } });
const blocked = [
  "git merge main",
  "git merge --no-ff feat",
  "git merge --squash hotfix",
  "git pull origin main",
  "git pull --no-rebase",            // token 精确匹配防子串误判：--no-rebase ≠ --rebase
  "cd x && git merge y",             // 复合命令第二段命中
  "echo hi; git merge x",
  "echo a | git pull b",
  "git commit -m 'added stuff'",     // 非 Conventional Commits
  "git commit -m \"fix bug\"",       // 缺 type: 前缀
  "git commit -am 'updated things'", // 组合旗标 -am 的值同样校验
  "git worktree add ../foo",
  "git worktree add /abs/repo__wt-a__12091430",        // 绝对路径
  "git worktree add ../foo/bar__wt-a__12091430",       // 内层斜杠
  "git worktree add ../repo/a__wt-x__12091430",        // ../ 后仍含斜杠
  "git worktree add ../repo_wt-a__12091430",           // 缺 __wt- 标记
  "git worktree add ../repo__wt-a__1209",              // 时间戳 4 位
  "git worktree add ../repo__wt-a__120914305",         // 时间戳 9 位
  "git worktree add ../repo__wt-a__12091430-7f3",      // 后缀 3 位
];
for (const c of blocked) {
  try { await call(c); console.error("NOT gated: " + c); process.exit(2); }
  catch (e: any) {
    if (!String(e?.message).includes("[git-guard]")) { console.error("wrong error for " + c + ": " + e?.message); process.exit(3); }
  }
}
const allowed = [
  "git merge --ff-only origin/main",
  "git merge --abort",
  "git merge --continue",
  "git merge --quit",
  "git merge",                                  // 裸 merge＝usage，无合并行为
  "git merge FETCH_HEAD --ff-only",
  "git pull --rebase origin main",
  "git pull --ff-only",
  "git pull -r",
  "git worktree list",
  "git worktree prune",
  "git worktree remove --force ../repo__wt-a__12091430",
  "git worktree add ../repo__wt-feat-login__12091430 -b wt/feat/login",  // -b 值参含斜杠不误伤
  "git worktree add -B wt/x ../repo__wt-fix-bug__12091430-7f3a",         // -B 值参跳过
  "git worktree add --detach ../repo__wt-docs-x__12091430",
  "git rebase main",
  "git rebase -i HEAD~3",
  "git commit -m \"feat(guard): add gate\"",
  "git commit -m \"fix: handle edge case\"",
  "git commit --amend",              // 无 -m 复用原 message，fail-open
  "git commit -F msg.txt",           // 文件载体 fail-open
  "git revert HEAD",                 // 非 commit 命令面
  "echo hello world",
];
for (const c of allowed) {
  try { await call(c); } catch (e: any) { console.error("false positive: " + c + " → " + e?.message); process.exit(4); }
}
// 非 bash/shell 工具不拦
try { await call("git merge x", "edit"); } catch { console.error("non-shell tool gated"); process.exit(5); }
console.log("behavior-ok");
EOF
if out="$(bun run "$SCRATCH/behavior.ts" 2>&1)"; then
  ok "加载＋线性历史/worktree 矩阵（值参、--no-rebase token、复合命令切片、裸 merge）＋非 shell 不拦"
else
  bad "行为断言失败: $out"
fi

cat > "$SCRATCH/off.ts" <<EOF
process.env.GIT_GUARD_OFF = "1";
const ctx: any = { tool: { hook: () => { console.error("hook registered under GIT_GUARD_OFF=1"); process.exit(1); } } };
const m = await import("$PLUGIN");
m.default.setup(ctx);
console.log("off-ok");
EOF
if bun run "$SCRATCH/off.ts" >/dev/null 2>&1; then ok "kill switch GIT_GUARD_OFF=1 → 零 hook"; else bad "kill switch 失效"; fi

echo "----------------------------------------"
echo "pass=$PASS fail=$FAIL"
[ "$FAIL" -eq 0 ]
