// agents-md-guard.ts — OpenCode V2 plugin: run agents-md-lint on the real file
// after any edit/write to AGENTS.md / AGENTS.global.md, and nudge the session
// with the failure output. 规则源：AGENTS.md 读写元规则（单条 ≤200B、全文 ≤12KB、
// 宽指针、自述/计数一致）。lint 做指针/计数交叉校验，目标必须是真实路径——tmp
// 候选会假红，故用 execute.after + prompt nudge（review-loop 房屋模式），不用
// execute.before 拦截。文件暂时超限但模型立即收到修复指引。
//
// 触发面：edit/write 且路径 basename 命中 /^AGENTS(\.global)?\.md$/。lint 缺失
// （ENOENT）→ 落盘并放行（fail-open）；lint 失败 → 同会话 60s 冷却内不重复 nudge。
//
// Kill switch: AGENTS_MD_GUARD_OFF=1 → setup 注册零 hook（插件惰性）。
// AGENTS_MD_GUARD_DEBUG=1 → 评估行落 <TMPDIR||/tmp>/opencode/agents-md-guard/debug.log。
// AGENTS_MD_LINT_CMD（默认 agents-md-lint，e2e 指向桩脚本）为测试缝。

import { execFile } from "node:child_process";
import { appendFileSync, mkdirSync } from "node:fs";
import { basename, resolve } from "node:path";

type ToolEvent = { tool?: string; sessionID?: string; input?: Record<string, unknown> };
type Ctx = {
  tool: { hook(kind: string, fn: (event: ToolEvent) => Promise<void>): unknown };
  session: { prompt(i: { sessionID: string; text: string }): Promise<unknown> };
};

const capFifo = (c: Map<string, number>, max = 1024) => {
  if (c.size > max) c.delete(c.keys().next().value as string); // size>max 蕴含非空
};

export default {
  id: "agents-md-guard",
  setup(ctx: Ctx) {
    if (process.env.AGENTS_MD_GUARD_OFF === "1") return;

    const LINT_CMD = process.env.AGENTS_MD_LINT_CMD || "agents-md-lint";
    const NUDGE_COOLDOWN_MS = 60_000;

    const tmpEnv = process.env.TMPDIR || "";
    const TMP_ROOT = (tmpEnv.startsWith("/") ? tmpEnv : "/tmp").replace(/\/+$/, "");
    const LOG_DIR = `${TMP_ROOT}/opencode/agents-md-guard`;

    const logF = (line: string) => {
      try {
        mkdirSync(LOG_DIR, { recursive: true });
        appendFileSync(`${LOG_DIR}/debug.log`, `${line}\n`);
      } catch {
        // logging is best-effort, never blocks gating
      }
    };
    const dbg = (line: string) => {
      if (process.env.AGENTS_MD_GUARD_DEBUG !== "1") return;
      logF(`[${new Date().toISOString()}] ${line}`);
    };

    const nudgedAt = new Map<string, number>(); // sid -> last nudge ts（防编辑-失败循环刷屏）

    // piped lint：10s SIGKILL；失败（非零退出）resolve {rc, out}，启动失败 resolve null（fail-open）
    const runLint = (file: string) =>
      new Promise<{ rc: number; out: string } | null>((resolveP) => {
        execFile(
          LINT_CMD,
          [file],
          { maxBuffer: 8 * 1024 * 1024, timeout: 10_000, killSignal: "SIGKILL" },
          (err, stdout, stderr) => {
            if (err && err.code === undefined && /ENOENT|EACCES/i.test(String(err.message ?? ""))) {
              resolveP(null); // lint 不在场：放行（fail-open）
              return;
            }
            const out = `${String(stdout ?? "")}\n${String(stderr ?? "")}`.trim();
            resolveP({ rc: err ? (typeof err.code === "number" ? err.code : 1) : 0, out });
          },
        );
      });

    ctx.tool.hook("execute.after", async (event: ToolEvent) => {
      try {
        const tool = String(event?.tool || "").toLowerCase();
        if (tool !== "edit" && tool !== "write" && tool !== "batch_edit") return; // Req: BEDIT1
        if (!event?.sessionID) return;
        const a: Record<string, unknown> = event?.input && typeof event.input === "object" ? event.input : {};
        // batch_edit（Req: BEDIT1）：无合法顶层路径键，只信 edits 扫描（防诱饵键短路，评审 F1），
        // 取首个 AGENTS(.global).md 命中；多文件命中逐一 lint 留待需要再扩
        const p: string =
          tool === "batch_edit" && Array.isArray(a.edits)
            ? String(
                a.edits
                  .map((e) => (e && typeof e === "object" ? e.path : ""))
                  .find((v) => typeof v === "string" && v && /^AGENTS(\.global)?\.md$/.test(basename(String(v)))) || "",
              )
            : ["filePath", "file_path", "path"]
                .map((k) => a[k])
                .find((v): v is string => typeof v === "string" && !!v) || "";
        if (!p || !/^AGENTS(\.global)?\.md$/.test(basename(String(p)))) return;
        const absp = p.startsWith("/") ? p : resolve(String(p)); // cwd-relative（v2.0.32 drift，review-loop S10 同款）
        dbg(`lint target ${absp} sid=${event.sessionID}`);
        const r = await runLint(absp);
        if (!r) {
          dbg(`lint unavailable, fail-open ${absp}`);
          return;
        }
        if (r.rc === 0) {
          dbg(`lint PASS ${absp}`);
          return;
        }
        const last = nudgedAt.get(event.sessionID) || 0;
        if (Date.now() - last < NUDGE_COOLDOWN_MS) {
          dbg(`cooldown BLOCK nudge sid=${event.sessionID}`);
          return;
        }
        nudgedAt.set(event.sessionID, Date.now());
        capFifo(nudgedAt);
        await ctx.session.prompt({
          sessionID: event.sessionID,
          text:
            `[agents-md-guard] AGENTS.md lint 未过（rc=${r.rc}，${absp}）。输出尾部：\n` +
            `${r.out.slice(-400)}\n` +
            `修复要点：单条 bullet ≤200 字节、全文 ≤12288 字节、宽指针 form/target/coverage 齐全、` +
            `自述与计数一致；修复后重跑 agents-md-lint ${absp} 确认再继续。豁免 AGENTS_MD_GUARD_OFF=1。`,
        });
        dbg(`nudged sid=${event.sessionID}`);
      } catch (e) {
        logF(`[${new Date().toISOString()}] handler error: ${(e as Error)?.message}`);
      }
    });
  },
};
