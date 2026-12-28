#!/usr/bin/env bash
# git-guard-selftest.sh — git-guard 铁律闸自检（模式照抄 genfile-guard-selftest.sh）
# 断言：①插件可加载（bun import，default export id 正确）
#      ②线性历史：merge/pull 缺 --ff-only/--rebase/-r BLOCK（--no-rebase 亦拦）；
#        --abort/--quit/--continue/裸 merge 放行
#      ③worktree add：非 ../、含斜杠、命名不合 __wt-...__<8位>(-4位) BLOCK；
#        合规命名（含 -b 值参、--detach）放行；list/remove/prune 不拦
#      ④切片：&&/;/|/换行 复合命令中第二段命中仍拦；非 bash 工具不拦
#      ⑤kill switch：GIT_GUARD_OFF=1 → 零 hook
#      ⑦git add 冲突标记闸：三标记/部分化石拦（显式＋git add . 全扫描），干净/仅=放行，kill switch
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLUGIN="${GIT_GUARD_PLUGIN:-$ROOT/git-guard/adapters/opencode/git-guard.ts}"
command -v bun >/dev/null 2>&1 || {
    echo "git-guard-selftest: bun unavailable, abort"; exit 127
}
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/git-guard-selftest.XXXXXX")"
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

cat >"$SCRATCH/behavior.ts" <<EOF
let cb: any = null;
const ctx: any = {
  tool: { hook: (ev: string, f: any) => { if (ev === "execute.before") cb = f; } },
  // v2 注册面在 before：合规 worktree add 会触发 registerWorktree → 补 session 桩免噪
  session: { get: async () => ({ parentID: null, location: { directory: "" } }) },
  // 空事件桩：v2 有订阅循环，立即返回的生成器 + cleanup() 才能让进程净退出
  event: { subscribe: async function* () { return; } },
};
const m = await import("$PLUGIN");
const cleanup = m.default.setup(ctx);
if (typeof cb !== "function") { console.error("execute.before hook not registered"); process.exit(1); }
const call = (cmd: string, tool = "bash") => cb({ tool, sessionID: "ses_selftest", input: { command: cmd } });
const blocked = [
  "git merge main",
  "git merge --no-ff feat",
  "git pull origin main",
  "git pull --no-rebase",            // token 精确匹配防子串误判：--no-rebase ≠ --rebase
  "cd x && git merge y",             // 复合命令第二段命中
  "echo hi; git merge x",
  "echo a | git pull b",
  "git commit -m 'added stuff'",     // 非 Conventional Commits
  "git commit -m \"fix bug\"",       // 缺 type: 前缀
  "git commit -am 'updated things'", // 组合旗标 -am 的值同样校验
  "git push origin wt/feat:master",   // 非主支不并主：refspec 直推主干
  "git push origin HEAD:master",      // HEAD 形态无法静态判定当前分支，教学改普通形态
  "git push origin :master",          // 删远端主干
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
// ag-211c60：KILL 尾注须指明服务级豁免——命令前缀 env 只作用子进程，hook 不可见（真机实证）
try { await call("git merge main"); console.error("NOT gated"); process.exit(6); }
catch (e: any) {
  if (!String(e?.message).includes("服务级生效")) { console.error("kill hint lacks service-level wording: " + e?.message); process.exit(6); }
}
console.log("hint-ok");
const allowed = [
  "git merge --ff-only origin/main",
  "git merge --squash hotfix",       // squash 整合不产生 merge commit（2026-12-09 用户裁定放行）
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
  "git push origin master",
  "git push origin main",
  "git push origin wt/feat",              // 推特性分支到同名远端 ✓
  "git push -u origin wt/feat",
  "git push --force-with-lease origin master",
  "git push origin :wt/old",              // 删远端特性分支 ✓
  "git commit -m \"feat(guard): add gate\"",
  "git commit -m \"feat(x): subject\n\nbody line\"",   // 多段消息：全命令面提取，换行不切碎引号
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
cleanup();
console.log("behavior-ok");
EOF
if out="$(bun run "$SCRATCH/behavior.ts" 2>&1)"; then
    ok "加载＋线性历史/worktree 矩阵（值参、--no-rebase token、复合命令切片、裸 merge）＋非 shell 不拦"
    echo "$out" | grep -q "hint-ok" && ok "kill switch hint names service-level exemption" || bad "kill switch hint 未指服务级豁免: $out"
else
    bad "行为断言失败: $out"
fi

cat >"$SCRATCH/off.ts" <<EOF
process.env.GIT_GUARD_OFF = "1";
const ctx: any = { tool: { hook: () => { console.error("hook registered under GIT_GUARD_OFF=1"); process.exit(1); } } };
const m = await import("$PLUGIN");
m.default.setup(ctx);
console.log("off-ok");
EOF
if bun run "$SCRATCH/off.ts" >/dev/null 2>&1; then ok "kill switch GIT_GUARD_OFF=1 → 零 hook"; else bad "kill switch 失效"; fi

# ⑥ janitor：真 git 仓——绿态（含纯噪声脏）自动清，真脏 nudge 不清
export GIT_GUARD_IDLE_MIN_S=0
export GIT_GUARD_NUDGE_COOLDOWN_S=0
MAIN="$SCRATCH/main"
git init -q "$MAIN" && git -C "$MAIN" config user.email t@t && git -C "$MAIN" config user.name t
echo r >"$MAIN/README.md" && git -C "$MAIN" add README.md && git -C "$MAIN" commit -q -m "chore: init"
W1="$SCRATCH/main__wt-feat-a__01010101"
W2="$SCRATCH/main__wt-fix-b__01010102"
git -C "$MAIN" worktree add "$W1" -b wt/a -q
git -C "$MAIN" worktree add "$W2" -b wt/b -q
echo a >"$W1/a.txt" && git -C "$W1" add a.txt && git -C "$W1" commit -q -m "feat: a"
git -C "$MAIN" merge --squash wt/a -q && git -C "$MAIN" commit -q -m "feat: squash a"
mkdir -p "$W1/.review-loop" && echo e >"$W1/.review-loop/e.md" # 纯噪声脏：不拦自动清
echo dirty >"$W2/dirty.txt"                                    # 真脏：nudge 不清

cat >"$SCRATCH/janitor.ts" <<EOF
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
const poll = async (f: () => boolean, ms = 5000) => {
  const end = Date.now() + ms;
  while (Date.now() < end) { if (f()) return true; await sleep(30); }
  return f();
};
const { existsSync } = await import("node:fs");
const { execFileSync } = await import("node:child_process");
const SID = "ses_janitor";
const MAIN = "$MAIN";
const prompts: string[] = [];
const q: any[] = [];
const ctx: any = {
  tool: { hook: (ev: string, f: any) => { if (ev === "execute.before") (ctx as any).before = f; } },
  session: {
    get: async () => ({ parentID: null, location: { directory: MAIN } }),
    prompt: async ({ text }: any) => { prompts.push(text); },
  },
  event: { subscribe: async function* () { let i = 0; while (true) { while (i >= q.length) { if ((q as any).closed) return; await sleep(20); } yield q[i++]; } } },
};
const m = await import("$PLUGIN");
const cleanup = m.default.setup(ctx);
// before 面：同一回调做门检＋janitor 注册（合规 add 放行并入册；钩子内 await 注册）
await ctx.before({ tool: "bash", sessionID: SID, input: { command: "git worktree add ../main__wt-feat-a__01010101 -b wt/a" } });
await ctx.before({ tool: "bash", sessionID: SID, input: { command: "git worktree add ../main__wt-fix-b__01010102 -b wt/b" } });
await sleep(400);
q.push({ type: "session.execution.succeeded", data: { sessionID: SID } });
const w1Gone = await poll(() => !existsSync("$W1"));
const w2Kept = existsSync("$W2");
if (!w1Gone) { console.error("janitor did not auto-remove clean worktree"); process.exit(2); }
if (!w2Kept) { console.error("janitor removed dirty worktree — content loss risk"); process.exit(3); }
if (!(await poll(() => prompts.length === 1))) { console.error("no janitor nudge for dirty worktree"); process.exit(4); }
if (!prompts[0].includes("main__wt-fix-b__01010102") || !prompts[0].includes("janitor")) {
  console.error("nudge missing path/branding: " + prompts[0]); process.exit(5);
}
let branchGone = false;
try { execFileSync("git", ["-C", MAIN, "rev-parse", "--verify", "-q", "refs/heads/wt/a"]); }
catch { branchGone = true; }
if (!branchGone) { console.error("branch wt/a not cascade-deleted"); process.exit(6); }
let branchBKept = true;
try { execFileSync("git", ["-C", MAIN, "rev-parse", "--verify", "-q", "refs/heads/wt/b"]); }
catch { branchBKept = false; }
if (!branchBKept) { console.error("branch wt/b wrongly deleted with dirty worktree"); process.exit(7); }
(q as any).closed = true;
cleanup();
console.log("janitor-ok");
EOF
if out="$(bun run "$SCRATCH/janitor.ts" 2>&1)"; then
    ok "janitor：绿态（纯噪声脏）自动 remove+branch -D，真脏 nudge 不清不动分支"
else
    bad "janitor 断言失败: $out"
fi

ADDREPO="$SCRATCH/addrepo"
git init -q "$ADDREPO" && git -C "$ADDREPO" config user.email t@t && git -C "$ADDREPO" config user.name t
printf '<<<<<<< HEAD\ncurrent\n=======\nincoming\n>>>>>>> feat\n' >"$ADDREPO/conflict.txt"
echo clean >"$ADDREPO/clean.txt"
printf 'Title\n=======\n\nsection\n' >"$ADDREPO/separator.md"
printf '<<<<<<< HEAD\npartial\n=======\n' >"$ADDREPO/fossil.txt"

# cd 前缀锚夹具（ag-276e7d）：B 仓含三标记 conflict.txt；会话锚仓 CDREPO 无标记——
# cd 后的 BLOCK 只能来自 B 仓文件，证明锚随 cd 移动而非停在会话目录
BREPO="$SCRATCH/brepo"
mkdir -p "$BREPO"
printf '<<<<<<< HEAD\ncurrent\n=======\nincoming\n>>>>>>> feat\n' >"$BREPO/conflict.txt"
CDREPO="$SCRATCH/cleanrepo"
mkdir -p "$CDREPO"
echo x >"$CDREPO/other.txt"
export GIT_GUARD_DEBUG=1 # 对照用例须证 anchor-miss 盲区可观测

cat >"$SCRATCH/addgate.ts" <<EOF
let cb: any = null;
let sess = "$ADDREPO";  // 会话目录可切换：cd 锚用例切到无标记仓
const ctx: any = {
  tool: { hook: (ev: string, f: any) => { if (ev === "execute.before") cb = f; } },
  session: { get: async () => ({ parentID: null, location: { directory: sess } }) },
  event: { subscribe: async function* () { return; } },
};
const cleanup = (await import("$PLUGIN")).default.setup(ctx);
const call = (cmd: string) => cb({ tool: "bash", sessionID: "ses_addgate", input: { command: cmd } });
const wantBlock = async (cmd: string, must: string) => { try { await call(cmd); throw new Error("NOT gated: " + cmd); }
  catch (e: any) { const m = String(e?.message); if (!m.includes("[git-guard]") || !m.includes(must)) throw new Error("bad deny for " + cmd + ": " + m); } };
const cases: Array<[string, () => Promise<void>]> = [
  ["a", async () => {
    await wantBlock("git add conflict.txt", "conflict.txt 第 1,5 行"); await wantBlock("git add .", "conflict.txt");
    await wantBlock('git add "conflict.txt"', "conflict.txt"); await wantBlock("git add *.txt", "conflict.txt");
  }],
  ["b", async () => { await call("git add clean.txt"); }],
  ["c", async () => { await call("git add separator.md"); }],  // 仅 ======= setext/RST 形态放行
  ["d", async () => { await wantBlock("git add fossil.txt", "fossil.txt"); }],
  ["f", async () => { await call("git status --porcelain"); await call("git commit -m \"chore: allow clean adds\""); }],
  ["cd", async () => {
    sess = "$CDREPO";  // 会话锚仓无 conflict.txt：拦只能来自 cd 锚命中的 B 仓文件
    await wantBlock("cd $BREPO && git add conflict.txt", "conflict.txt 第 1,5 行");
    await call("git add conflict.txt");  // 对照：无 cd → 锚回退会话目录（无该文件）放行
  }],
];
for (const [name, f] of cases) await f().then(() => console.log("CASE " + name + " PASS")).catch((e: any) => { console.error("CASE " + name + " FAIL: " + (e?.message ?? e)); process.exit(2); });
cleanup(); console.log("addgate-ok");
EOF
if out="$(bun run "$SCRATCH/addgate.ts" 2>&1)"; then
    addok() { echo "$out" | grep -q "CASE $1 PASS" && ok "$2" || bad "$2 未过: $out"; }
    addok a "blocks git add of conflict-marker files（三标记拦＋行号拒因＋git add . 全扫描拦）"
    echo "$out" | grep -q "CASE b PASS" && echo "$out" | grep -q "CASE f PASS" && ok "b/f：干净文件放行＋非 git add 命令不受影响" || bad "b/f 未过: $out"
    addok c "c：仅 ======= 分隔行（setext/RST）放行"
    addok d "d：部分化石（<<<+===，无 >>>）拦"
    addok cd "resolves add anchor from cd prefix"
    grep -q "anchor-miss $CDREPO/conflict.txt" "${TMPDIR:-/tmp}/opencode/git-guard/guard-debug.log" 2>/dev/null &&
        ok "anchor-miss dbg：对照用例锚落空路径落日志可观测" || bad "anchor-miss dbg 未落盘"
else
    bad "add 闸断言失败: $out"
fi
if GIT_GUARD_OFF=1 bun -e 'const ctx = { tool: { hook: () => process.exit(1) } }; const m = await import("'"$PLUGIN"'"); m.default.setup(ctx);' >/dev/null 2>&1; then ok "e：GIT_GUARD_OFF=1 → 零 hook 全放行"; else bad "e kill switch 失效"; fi

echo "----------------------------------------"
[ "$FAIL" -eq 0 ] && echo "all $PASS cases passed" || {
    echo "pass=$PASS fail=$FAIL"; exit 1
}
