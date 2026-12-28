// settle-auto.ts — OpenCode V2 plugin: run `silicon-memory settle` automatically
// when a top-level session goes idle after making product edits, and relay the
// agent_actions hints to the LLM. 角色边界（AGENTS.md 经验记忆节）：任务 owner
// load+settle；dispatcher/只读 subagent 仅 load——本闸只对顶层会话代跑 settle。
// LLM 只做 capture 判断（三信号裁决），不再负责「记得跑命令」（反射弧方案 #6）。
//
// Pattern copied from review-loop-trigger.ts（execute.after 观测＋execution.succeeded
// 空闲门＋session.prompt 注入）；CLI 代跑 execFile piped，绝不触 TTY。
//
// 防循环（nudge → 新回合 → 新编辑 → 再 settle → 再 nudge 的环）三道门：
// ①编辑窗口关闭——settle 尝试后（成败均）清出会话编辑资格，须新编辑才重新武装；
// ②注入冷却——同会话注入间隔 ≥ SETTLE_AUTO_NUDGE_COOLDOWN_S（默认 1800s）；
// ③子会话/纯规划者跳过（角色边界）。
// 已知缺口：settle 失败（CLI 缺失/超时）同样清资格——本次收尾沉淀丢失，下次编辑
// 窗口重试；错误落盘可诊断，用户可手动跑 settle 兜底。
//
// Kill switch: SETTLE_AUTO_OFF=1 → setup 注册零 hook（插件惰性）。
// SETTLE_AUTO_DEBUG=1 → 评估行落 <TMPDIR||/tmp>/opencode/settle-auto/debug.log。
// SETTLE_AUTO_IDLE_MIN_S（默认 10，e2e 用 0）、SETTLE_AUTO_NUDGE_COOLDOWN_S（默认 1800）、
// SETTLE_AUTO_CMD（默认 silicon-memory，e2e 指向桩脚本）为测试缝。

import { execFile } from "node:child_process";
import { appendFileSync, mkdirSync } from "node:fs";

type ToolEvent = { tool?: string; sessionID?: string; input?: Record<string, unknown> };
type AgentAction = { skill?: string; action?: string; hint?: string };
type Ctx = {
  tool: { hook(kind: string, fn: (event: ToolEvent) => void | Promise<void>): unknown };
  session: {
    get(i: {
      sessionID: string;
    }): Promise<
      { parentID?: string; agent?: string; location?: { directory?: string }; directory?: string } | undefined
    >;
    prompt(i: { sessionID: string; text: string }): Promise<unknown>;
  };
  event: { subscribe(o: { signal: AbortSignal }): AsyncIterable<{ type?: string; data?: { sessionID?: string } }> };
};

// 纯规划者判定（review-loop-trigger 同款）：规划者非任务 owner，不代跑 settle
const PLANISH = /prometheus|plan builder|plan consultant|plan critic|plan mode|^plan$/i;

const capFifo = (c: Map<string, number> | Set<string>, max = 4096) => {
  if (c.size > max) c.delete(c.keys().next().value as string); // size>max 蕴含非空
};

export default {
  id: "settle-auto",
  setup(ctx: Ctx) {
    if (process.env.SETTLE_AUTO_OFF === "1") return;

    const IDLE_MIN_MS = (() => {
      const n = Number.parseInt(process.env.SETTLE_AUTO_IDLE_MIN_S ?? "", 10);
      return Number.isSafeInteger(n) && n >= 0 ? n * 1000 : 10_000;
    })();
    const NUDGE_COOLDOWN_MS = (() => {
      const n = Number.parseInt(process.env.SETTLE_AUTO_NUDGE_COOLDOWN_S ?? "", 10);
      return Number.isSafeInteger(n) && n >= 0 ? n * 1000 : 1_800_000;
    })();
    const SETTLE_CMD = process.env.SETTLE_AUTO_CMD || "silicon-memory";

    const tmpEnv = process.env.TMPDIR || "";
    const TMP_ROOT = (tmpEnv.startsWith("/") ? tmpEnv : "/tmp").replace(/\/+$/, "");
    const LOG_DIR = `${TMP_ROOT}/opencode/settle-auto`;

    const logF = (line: string) => {
      try {
        mkdirSync(LOG_DIR, { recursive: true });
        appendFileSync(`${LOG_DIR}/debug.log`, `${line}\n`);
      } catch {
        // logging is best-effort, never blocks gating
      }
    };
    const dbg = (line: string) => {
      if (process.env.SETTLE_AUTO_DEBUG !== "1") return;
      logF(`[${new Date().toISOString()}] ${line}`);
    };

    const productEdits = new Set<string>(); // 有产品编辑的顶层/子会话 sid（资格，settle 尝试后清出）
    const nudgedAt = new Map<string, number>(); // sid -> last nudge ts（注入冷却）
    const idleTimers = new Map<string, NodeJS.Timeout>(); // sid -> pending Timeout（空闲门：更近完成取消重挂）

    // settle 代跑：piped execFile，30s SIGKILL 超时；失败 resolve null（调用方清资格＋落盘）。
    // 观测性（2026-12-15 事故）：done 行无条件落盘（原 DEBUG 门控致 202 连败潜伏 4 天无人见）；
    // 失败行区分 rc≠0 / 超时 SIGKILL 并带 stderr 片段（原 err.message 两种形态不可分）。
    const runSettle = (dir: string, sid: string) =>
      new Promise<{ agent_actions?: AgentAction[] } | null>((resolve) => {
        const t0 = Date.now();
        execFile(
          SETTLE_CMD,
          ["settle", "--project", dir, "--session", sid, "--json"],
          { maxBuffer: 16 * 1024 * 1024, timeout: 30_000, killSignal: "SIGKILL" },
          (err, stdout, stderr) => {
            const dur = Date.now() - t0;
            if (err) {
              const why = err.killed ? `timeout sig=${err.signal ?? "?"}` : `rc=${err.code ?? "?"}`;
              const tail = String(stderr ?? "")
                .trim()
                .replace(/\s+/g, " ")
                .slice(0, 160);
              logF(`[${new Date().toISOString()}] settle failed sid=${sid}: ${why} ${dur}ms stderr=${tail}`);
              resolve(null);
              return;
            }
            let out = null;
            try {
              out = JSON.parse(String(stdout ?? "{}"));
            } catch {
              logF(`[${new Date().toISOString()}] settle output not JSON sid=${sid}: ${dur}ms`);
              resolve(null);
              return;
            }
            const n = Array.isArray(out?.agent_actions) ? out.agent_actions.length : 0;
            logF(`[${new Date().toISOString()}] settle done sid=${sid}: ${dur}ms actions=${n}`);
            resolve(out);
          },
        );
      });

    const evaluateIdle = async (id: string) => {
      try {
        if (!productEdits.has(id)) {
          dbg(`gate=edits BLOCK id=${id}`);
          return;
        }
        const s = await ctx.session.get({ sessionID: id });
        if (s?.parentID) {
          dbg(`gate=parentID BLOCK (subagent, 仅 load 不 settle) id=${id}`);
          return;
        }
        const dir = s?.location?.directory || s?.directory || "";
        if (!dir) return;
        // 纯规划者 defer（角色边界：规划者非任务 owner）
        if (PLANISH.test(String(s?.agent || ""))) {
          dbg(`gate=planish BLOCK id=${id}`);
          return;
        }
        productEdits.delete(id); // 编辑窗口关闭：成败均清出，须新编辑重新武装（防循环门①）

        const last = nudgedAt.get(id) || 0;
        if (Date.now() - last < NUDGE_COOLDOWN_MS) {
          dbg(`gate=cooldown BLOCK id=${id}`);
          return;
        }

        const out = await runSettle(dir, id);
        const actions = Array.isArray(out?.agent_actions) ? out.agent_actions : [];
        dbg(`settle done id=${id} actions=${actions.length}`);
        if (!actions.length) return;

        nudgedAt.set(id, Date.now());
        capFifo(nudgedAt, 1024);
        const lines = actions.map((a) => `- ${a.skill}/${a.action}: ${a.hint || ""}`).join("\n");
        await ctx.session.prompt({
          sessionID: id,
          text:
            `[silicon-memory settle 自动收尾] 已代跑 settle（--project ${dir} --session ${id}）。agent_actions:\n` +
            `${lines}\n` +
            `按经验纪律裁决：命中三信号（踩 bug/有权衡决策/可复用坑位）任一 → 写草稿（/tmp/opencode 豁免面）经 ` +
            `silicon-memory memory capture experience --from 落盘；有 material → project-compound ingest；零信号 → 跳过勿编造。` +
            `本提示由 settle-auto 插件发出，30min 冷却内不重复。`,
        });
        dbg(`nudged id=${id}`);
      } catch (e) {
        logF(`[${new Date().toISOString()}] handler error sid=${id}: ${(e as Error)?.message}`);
      }
    };

    // 编辑观测（review-loop-trigger 同款简化版）：edit/write 成功（execute.after）即记资格。
    // 路径形态不校验——settle 是收尾动作，宽资格无害（规划者/子会话在下游门拦）。
    ctx.tool.hook("execute.after", (event: ToolEvent) => {
      const tool = String(event?.tool || "").toLowerCase();
      if (tool !== "edit" && tool !== "write" && tool !== "batch_edit") return; // Req: BEDIT1：批量编辑同记资格
      if (!event?.sessionID) return;
      productEdits.add(event.sessionID);
      capFifo(productEdits);
    });

    // session.execution.succeeded ＋ 空闲门（review-loop-trigger 同款：更近完成取消重挂）
    const controller = new AbortController();
    let backoffMs = 1_000;
    void (async () => {
      while (!controller.signal.aborted) {
        try {
          for await (const event of ctx.event.subscribe({ signal: controller.signal })) {
            backoffMs = 1_000;
            if (event?.type !== "session.execution.succeeded") continue;
            const id = event?.data?.sessionID;
            if (!id) continue;
            const prev = idleTimers.get(id);
            if (prev) clearTimeout(prev);
            const t = setTimeout(() => {
              idleTimers.delete(id);
              evaluateIdle(id).catch((e: unknown) =>
                logF(`[${new Date().toISOString()}] eval crashed sid=${id}: ${(e as Error)?.message}`),
              );
            }, IDLE_MIN_MS);
            if (t && typeof t.unref === "function") t.unref();
            idleTimers.set(id, t);
          }
          if (controller.signal.aborted) return;
          logF(`[${new Date().toISOString()}] event loop ended; resubscribing in ${backoffMs}ms`);
        } catch (e) {
          if (controller.signal.aborted) return;
          logF(
            `[${new Date().toISOString()}] event loop crashed: ${(e as Error)?.message}; resubscribing in ${backoffMs}ms`,
          );
        }
        await new Promise((r) => setTimeout(r, backoffMs));
        backoffMs = Math.min(backoffMs * 2, 30_000);
      }
    })();

    return () => {
      controller.abort();
      for (const t of idleTimers.values()) {
        if (t) clearTimeout(t);
      }
      idleTimers.clear();
    };
  },
};
