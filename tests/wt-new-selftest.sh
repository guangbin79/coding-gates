#!/usr/bin/env bash
# wt-new-selftest.sh — wt-new 铸名器＋janitor WT-REGISTER 入册集成自检：A1 形状（直执钉
# shebang/exec-bit；用例集读 wt-name-cases.tsv 共享夹具，F7 与 strategy 双生成器防漂移）／
# A2 撞名自愈（mock 子 shell scoped）／A3 绝对落点／A4 -m 单行／A5 违规教公式（夹具 reject 行，
# 含 refname 禁字）／A6 钩子三形状＋负控／A7 三 selftest 回归
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WTNEW="$ROOT/bin/wt-new"
FIXTURE="$ROOT/tests/wt-name-cases.tsv"
PLUGIN="${GIT_GUARD_PLUGIN:-$ROOT/git-guard/adapters/opencode/git-guard.ts}"
command -v bun >/dev/null 2>&1 || {
    echo "wt-new-selftest: bun unavailable, abort"; exit 127
}
command -v git >/dev/null 2>&1 || {
    echo "wt-new-selftest: git unavailable, abort"; exit 127
}
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/wt-new-selftest.XXXXXX")"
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
marker_of() { printf '%s\n' "$1" | sed -n 's/^WT-REGISTER://p'; }
MAIN="$SCRATCH/main"
git init -q "$MAIN" && git -C "$MAIN" config user.email t@t && git -C "$MAIN" config user.name t
echo base >"$MAIN/tracked.txt" && git -C "$MAIN" add tracked.txt && git -C "$MAIN" commit -q -m "chore: init"
WTPARENT="$(dirname "$(cd "$MAIN" && pwd -P)")" # 物理路径：git 回报物理 getcwd（symlink 平台防假红）
# A1 铸名形状（直执——钉 shebang/exec-bit 契约；夹具 ok 行逐行验形，REPO 占位符替换实仓名）
a1_bad=0
a1_n=0
while IFS=$'\t' read -r in1 verdict exp1; do
    case "$in1" in "" | \#*) continue ;; esac
    [ "$verdict" = "ok" ] || continue
    a1_n=$((a1_n + 1))
    n1="$("$WTNEW" -m -C "$MAIN" "$in1")"
    rc1=$?
    if [ "$rc1" -ne 0 ] || ! printf '%s' "$n1" | grep -Eq "${exp1/REPO/main}"; then
        a1_bad=1
        bad "A1 铸名形状异常 [$in1]: rc=$rc1 name=$n1 expect=$exp1"
    fi
done <"$FIXTURE"
[ "$a1_n" -ge 1 ] || {
    a1_bad=1
    bad "A1 夹具 0 ok 行（空转假绿防线）"
}
[ "$a1_bad" -eq 0 ] && ok "A1 铸名形状（夹具 $a1_n ok 行，REPO__wt-TYPE-BRIEF__8位时间戳-4hex 后缀恒在场，直执钉 shebang/exec-bit）"
# A2 撞名自愈：mock 钉死铸名输出（子 shell scoped——赋值语句形前缀会驻留 shell 污染后续用例）
MOCK="$SCRATCH/mockbin"
mkdir -p "$MOCK"
printf '#!/bin/sh\nprintf "01020304\\n"\n' >"$MOCK/date"
chmod +x "$MOCK/date"
cat >"$MOCK/od" <<'EOF'
#!/bin/sh
n="$(cat "$WTN_OD_SEQ" 2>/dev/null || echo 0)"
echo $((n+1)) > "$WTN_OD_SEQ"
if [ "$n" -eq 0 ]; then printf 'abcd\n'; else printf 'ff%02x\n' "$n"; fi
EOF
chmod +x "$MOCK/od"
COLLIDE="$WTPARENT/main__wt-a2-b2__01020304-abcd"
mkdir -p "$COLLIDE"
out2="$( (
    export WTN_OD_SEQ="$SCRATCH/od.seq"
    PATH="$MOCK:$PATH" bash "$WTNEW" -C "$MAIN" a2-b2
) 2>"$SCRATCH/a2.err")"
rc2=$?
p2="$(marker_of "$out2")"
[ "$rc2" -eq 0 ] && [ "$p2" = "$WTPARENT/main__wt-a2-b2__01020304-ff01" ] && [ -d "$p2" ] && [ -d "$COLLIDE" ] &&
    ok "A2 撞名自愈：初掷撞预置目录→重掷后缀成功（$p2），原目录未被触碰" ||
    bad "A2 撞名自愈异常: rc=$rc2 marker=$p2 stderr=$(cat "$SCRATCH/a2.err")"
# A3 绝对路径落点＝主仓同级父目录（-C 相对路径传入照样绝对落位）
out3="$( (cd "$SCRATCH" && bash "$WTNEW" -C ./main a3-b3) )"
rc3=$?
p3="$(marker_of "$out3")"
case "$p3" in
"$WTPARENT"/main__wt-a3-b3__[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]-[0-9a-f][0-9a-f][0-9a-f][0-9a-f])
    [ "$rc3" -eq 0 ] && [ -d "$p3" ] && ok "A3 绝对路径落点＝主仓同级父目录（-C 相对路径免疫）: $p3" || bad "A3 创建失败: rc=$rc3 $p3"
    ;;
*) bad "A3 落点形状/位置异常: rc=$rc3 marker=$p3" ;;
esac
# A4 -m 仅铸名（夹具第 2 ok 行）：单行纯名输出、无标记、零创建（目录与分支均不存在）
in4="$(awk -F'\t' '$2=="ok"{c++; if (c == 2) { print $1; exit }}' "$FIXTURE")"
exp4="$(awk -F'\t' '$2=="ok"{c++; if (c == 2) { print $3; exit }}' "$FIXTURE")"
exp4="${exp4/REPO/main}"
out4="$(bash "$WTNEW" -m -C "$MAIN" "$in4")"
rc4=$?
[ "$rc4" -eq 0 ] && [ "$(printf '%s\n' "$out4" | wc -l)" -eq 1 ] &&
    printf '%s' "$out4" | grep -Eq "$exp4" &&
    ! printf '%s' "$out4" | grep -q "WT-REGISTER" &&
    ! ls -d "$WTPARENT"/main__wt-"$in4"__* >/dev/null 2>&1 &&
    ! git -C "$MAIN" rev-parse -q --verify "refs/heads/$out4" >/dev/null 2>&1 &&
    ok "A4 -m 仅铸名单行打印、零创建零标记: $out4" || bad "A4 -m 行为异常: rc=$rc4 out=$out4 in=$in4"
# A5 参数违规（夹具 reject 行：空白/斜杠/无连字符/空段/refname 禁字）exit≠0 且拒因教公式
a5_bad=0
a5_n=0
while IFS=$'\t' read -r in5 verdict exp5; do
    case "$in5" in "" | \#*) continue ;; esac
    [ "$verdict" = "reject" ] || continue
    a5_n=$((a5_n + 1))
    if bash "$WTNEW" -C "$MAIN" "$in5" >/dev/null 2>"$SCRATCH/a5.err"; then
        a5_bad=1
        bad "A5 违规参数未拦: [$in5]"
    elif ! grep -q "$exp5" "$SCRATCH/a5.err"; then
        a5_bad=1
        bad "A5 拒因未含 [$exp5]: [$in5] $(cat "$SCRATCH/a5.err")"
    fi
done <"$FIXTURE"
[ "$a5_n" -ge 1 ] || {
    a5_bad=1
    bad "A5 夹具 0 reject 行（空转假绿防线）"
}
[ "$a5_bad" -eq 0 ] && ok "A5 参数违规（夹具 $a5_n reject 行）全拦＋拒因教公式"
# A6 钩子集成：真实创建一枚 worktree，before 不拦铸名命令＋after 解析真实 stdout 标记
# → guard-debug.log 留痕 janitor registered (wt-new) <path> sid=<sid>（三形状逐 sid＋负控）
BRIEF6="b6$(printf '%04x' $((RANDOM % 65536)))"
out6="$(bash "$WTNEW" -C "$MAIN" "a6-$BRIEF6")"
rc6=$?
p6="$(marker_of "$out6")"
cat >"$SCRATCH/wtn.ts" <<EOF
const hooks: any = {};
const ctx: any = { tool: { hook: (ev: string, f: any) => { hooks[ev] = f; } },
  session: { get: async () => ({ parentID: null, location: { directory: "$MAIN" } }) },
  event: { subscribe: async function* () { return; } } };
const m = await import("$PLUGIN"); const cleanup = m.default.setup(ctx);
if (typeof hooks["execute.before"] !== "function" || typeof hooks["execute.after"] !== "function") { console.error("hook not registered"); process.exit(1); }
const cmd = 'bash "$WTNEW" -C "$MAIN" a6-$BRIEF6';
const drive = (sid: string, result: any) =>
  hooks["execute.after"]({ tool: "bash", sessionID: sid, input: { command: cmd }, result });
try {
  await hooks["execute.before"]({ tool: "bash", sessionID: "ses_wtn", input: { command: cmd } });
  await drive("ses_wtn", { output: process.env.WTN_OUT }); // 形状① output
  await drive("ses_wtn_meta", { metadata: { output: process.env.WTN_OUT } }); // 形状②
  await drive("ses_wtn_content", { content: [{ type: "text", text: process.env.WTN_OUT }] }); // 形状③
  await drive("ses_wtn_neg", { output: "no marker here" }); // 负控：无标记不入册
  console.log("PASS hook-matrix");
} catch (e: any) { console.error("hook-threw: " + e?.message); process.exit(2); }
cleanup();
console.log("wtn-ok");
EOF
out6d=""
if [ "$rc6" -eq 0 ] && [ -n "$p6" ] && out6d="$(WTN_OUT="$out6" bun run "$SCRATCH/wtn.ts" 2>&1)" &&
    echo "$out6d" | grep -q "PASS hook-matrix" && echo "$out6d" | grep -q "wtn-ok"; then
    LOG="${TMPDIR:-/tmp}/opencode/git-guard/guard-debug.log"
    if [ -f "$LOG" ] &&
        grep -Eq "janitor registered \(wt-new\) $p6 sid=ses_wtn$" "$LOG" &&
        grep -Eq "janitor registered \(wt-new\) $p6 sid=ses_wtn_meta$" "$LOG" &&
        grep -Eq "janitor registered \(wt-new\) $p6 sid=ses_wtn_content$" "$LOG" &&
        ! grep -qF "janitor registered (wt-new) $p6 sid=ses_wtn_neg" "$LOG"; then
        ok "A6 钩子集成：before 不拦＋after 三形状标记均入册＋负控不入册，含 $p6"
    else
        bad "A6 注册态缺失/负控误入册（guard-debug.log 无三形状 janitor registered (wt-new) $p6 或含 ses_wtn_neg）"
    fi
else
    bad "A6 钩子驱动异常: rc=$rc6 ${out6d:-<empty>}"
fi
# A7 既有三 selftest 回归
for t in git-guard-selftest git-guard-wt-gate-selftest wt-create-gate-selftest; do
    if out7="$(bash "$ROOT/tests/$t.sh" 2>&1)"; then
        ok "A7 回归 $t.sh 全绿"
    else
        bad "A7 回归破 $t.sh: $out7"
    fi
done

echo "----------------------------------------"
[ "$FAIL" -eq 0 ] && echo "all $PASS cases passed" || {
    echo "pass=$PASS fail=$FAIL"; exit 1
}
