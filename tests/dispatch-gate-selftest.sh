#!/usr/bin/env bash
# dispatch-gate-selftest.sh — dispatch-gate-enforcer 非 agora 派发面仪式闸自检
# HOME 沙箱：marker 目录随 HOME 沙箱化（插件在 setup 期读 HOME，全程不触真 HOME）。
# 断言（与任务断言清单一一对应）：
#   a1 无 marker＋general → 拒且错误信息含「dispatch-gate」
#   a2 无 marker＋explore/vision → 放行（透传内层语义；debug-off 零落 log）
#   a3 有 marker＋general → 放行（含 0 字节 marker＝存在性契约）
#   a4 DISPATCH_GATE_OFF=1 → 钩子零注册
#   a5 注入向量＝marker 路径造成目录（EISDIR）→ 放行且 gate-debug.log 行数差恰 1
#   a6 opencode_session_create 无 marker → 拒且文案含 marker 绝对路径与 DISPATCH_GATE_OFF
#   a7 只注册无关工具名 → setup 不崩、零拦截（no-op 断言）
#   a8 automation_create 携 action.to.subagent 且无 marker → 拒（对照：explore 放行、无 to.subagent 放行；
#      mirror：subagent 缺 agent 字段仍拦；无 sessionID 早退放行钉死）
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLUGIN="$ROOT/dispatch-gate/dispatch-gate-enforcer.ts"
command -v bun >/dev/null 2>&1 || {
    echo "dispatch-gate-selftest: bun unavailable, abort"; exit 127
}
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/dispatch-gate-selftest.XXXXXX")"
trap 'rm -rf "$SCRATCH"' EXIT
export PLUGIN_PATH="$PLUGIN" # 供沙箱 TS 经 process.env 读插件路径（引号 heredoc 免 bash 展开）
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

# a1–a3＋a5–a8 行为驱动：假 ctx 捕获 execute.before 回调，直接驱动
cat >"$SCRATCH/behavior.ts" <<'EOF'
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
const HOME = process.env.HOME as string;
const MARKER_DIR = `${HOME}/.agents-agora-plaza/state/dispatch-gate`;
const m = await import(process.env.PLUGIN_PATH as string);
const mk = () => {
    const h: any = { cb: null };
    const ctx: any = { tool: { hook: (ev: string, f: any) => { if (ev === "execute.before") h.cb = f; } } };
    m.default.setup(ctx);
    if (typeof h.cb !== "function") die(9, "execute.before hook not registered");
    return h;
};
const call = (h: any, tool: string, input: any, sid = "ses_selftest") => h.cb({ tool, sessionID: sid, input });
const logLines = () =>
    existsSync(`${MARKER_DIR}/gate-debug.log`)
        ? readFileSync(`${MARKER_DIR}/gate-debug.log`, "utf8").split("\n").filter((l) => l.trim()).length
        : 0;
const die = (code: number, msg: string) => { console.error(msg); process.exit(code); };

// a1 无 marker＋general → 拒且错误信息含「dispatch-gate」
const h = mk();
try { await call(h, "subagent", { agent: "general", prompt: "x" }); die(1, "a1 NOT gated"); }
catch (e: any) { if (!String(e?.message).includes("dispatch-gate")) die(1, "a1 wrong error: " + e?.message); }
const cAfterA1 = logLines();

// a2 无 marker＋explore/vision → 放行（钩子不抛错，透传内层语义）
try { await call(h, "subagent", { agent: "explore", prompt: "x" }); }
catch (e: any) { die(1, "a2 false positive: " + e?.message); }
try { await call(h, "subagent", { agent: "vision", prompt: "x" }); }
catch (e: any) { die(1, "a2-vision false positive: " + e?.message); }
// debug-off 钉死：PASS 决定不落 log（a1 的 BLOCK 一行之外零增量）
const cAfterA2 = logLines();
if (cAfterA2 - cAfterA1 !== 0) die(1, `a2 log diff=${cAfterA2 - cAfterA1} (debug-off must not log PASS)`);

// a3 有 marker＋general → 放行（空文件 marker 亦放行——存在性契约，内容不校验）
mkdirSync(MARKER_DIR, { recursive: true });
writeFileSync(`${MARKER_DIR}/ses_selftest.md`, "ritual");
try { await call(h, "subagent", { agent: "general", prompt: "x" }); }
catch (e: any) { die(1, "a3 gated with marker: " + e?.message); }
writeFileSync(`${MARKER_DIR}/ses_empty.md`, "");
try { await call(h, "subagent", { agent: "general", prompt: "x" }, "ses_empty"); }
catch (e: any) { die(1, "a3-empty-marker gated: " + e?.message); }

// a5 注入向量：marker 路径造成目录（EISDIR）→ 放行且 gate-debug.log 行数差恰 1
const before = logLines();
mkdirSync(`${MARKER_DIR}/ses_dir.md`, { recursive: true });
try { await call(h, "subagent", { agent: "general", prompt: "x" }, "ses_dir"); }
catch (e: any) { die(1, "a5 gated on EISDIR: " + e?.message); }
const diff = logLines() - before;
if (diff !== 1) die(1, `a5 log line diff=${diff} (want 1)`);

// a6 opencode_session_create 无 marker → 拒且文案含 marker 绝对路径与 DISPATCH_GATE_OFF
const h6 = mk(); // 新 sessionID，marker 不在场
try { await call(h6, "opencode_session_create", { agent: "general", title: "x" }, "ses_a6"); die(1, "a6 NOT gated"); }
catch (e: any) {
    const msg = String(e?.message);
    if (!msg.includes(`${MARKER_DIR}/ses_a6.md`) || !msg.includes("DISPATCH_GATE_OFF")) die(1, "a6 wrong error: " + msg);
}

// a7 只注册无关工具名 → 零拦截（no-op 断言；setup 不崩已由 mk() 覆盖）
try { await call(h6, "read", { path: "/etc/hostname" }); }
catch (e: any) { die(1, "a7 unrelated tool gated: " + e?.message); }

// a8 automation_create 携 action.to.subagent 且无 marker → 拒（2027-01-02 真机无证探针实证 schema）
try { await call(h6, "automation_create", { action: { type: "prompt", prompt: "p", to: { subagent: "general" } } }, "ses_a6"); die(1, "a8 NOT gated"); }
catch (e: any) { if (!String(e?.message).includes("dispatch-gate")) die(1, "a8 wrong error: " + e?.message); }

// a8-readonly：automation_create 携只读 subagent（explore）→ 无 marker 放行
try { await call(h6, "automation_create", { action: { type: "prompt", prompt: "p", to: { subagent: "explore" } } }, "ses_a6"); }
catch (e: any) { die(1, "a8-readonly explore gated: " + e?.message); }

// a8-no-subagent：automation_create 无 to.subagent → 不属拦截面，放行
try { await call(h6, "automation_create", { action: { type: "prompt", prompt: "p" } }, "ses_a6"); }
catch (e: any) { die(1, "a8-no-subagent gated: " + e?.message); }
// a8-mirror：subagent 缺 agent 字段 → 按可写拦（分类 fail-close 钉死，防统一成豁免面漏拦）
try { await call(h6, "subagent", { prompt: "x" }, "ses_a6"); die(1, "agent-less subagent NOT gated"); }
catch (e: any) { if (!String(e?.message).includes("dispatch-gate")) die(1, "agent-less subagent wrong error: " + e?.message); }
// 无 sessionID 事件 → 早退放行（契约钉死）
try { await h6.cb({ tool: "subagent", input: { agent: "general", prompt: "x" } }); }
catch (e: any) { die(1, "no-sessionID gated: " + e?.message); }

// a9 无 SPIKE marker＋任意调用 → gate-spike.log 不产生（零记录契约）
try { await call(h6, "read", { path: "/x" }); } catch {}
if (existsSync(`${MARKER_DIR}/gate-spike.log`)) die(1, "a9 spike log created without SPIKE marker");

// a10 有 SPIKE marker＋非覆盖集工具名调用 → gate-spike.log 恰 +1 行且含该工具名
writeFileSync(`${MARKER_DIR}/SPIKE`, "spike");
try { await call(h6, "read", { path: "/x" }); } catch {}
const spike = readFileSync(`${MARKER_DIR}/gate-spike.log`, "utf8").split("\n").filter((l) => l.trim());
if (spike.length !== 1) die(1, "a10 spike line count=" + spike.length + " (want 1)");
if (!spike[0].includes("read")) die(1, "a10 spike line missing tool name: " + spike[0]);
console.log("behavior-ok");
EOF
if out="$(HOME="$SCRATCH" bun run "$SCRATCH/behavior.ts" 2>&1)"; then
    ok "a1/a2/a3/a5/a6/a7/a8＋a8 对照（含 EISDIR fail-open 行差恰 1、opencode_session_create 文案三要素）"
else
    bad "行为断言失败: $out"
fi

# a4 kill switch：DISPATCH_GATE_OFF=1 → 零 hook
cat >"$SCRATCH/off.ts" <<'EOF'
process.env.DISPATCH_GATE_OFF = "1";
const ctx: any = { tool: { hook: () => { console.error("hook registered under DISPATCH_GATE_OFF=1"); process.exit(1); } } };
const m = await import(process.env.PLUGIN_PATH as string);
m.default.setup(ctx);
console.log("off-ok");
EOF
if aout="$(HOME="$SCRATCH" bun run "$SCRATCH/off.ts" 2>&1)"; then
    ok "a4 kill switch DISPATCH_GATE_OFF=1 → 零 hook"
else
    bad "a4 kill switch 失效: $aout"
fi

echo "----------------------------------------"
echo "pass=$PASS fail=$FAIL"
[ "$FAIL" -eq 0 ]
