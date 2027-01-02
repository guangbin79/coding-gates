// dispatch-gate-enforcer.ts — OpenCode V2 plugin: gate non-agora delegation
// faces (subagent / opencode_session_create / automation_create) behind a dispatch-ritual
// marker file: HOME/.agents-agora-plaza/state/dispatch-gate/<sessionID>.md.
// Pattern copied from req-gate-enforcer.ts / genfile-guard.ts（coding-gates 房屋
// 模式：V2 plain-object default export、execute.before throw 即拦、BUILTIN-ONLY
// imports、日志落盘不落 TTY、kill switch 零注册）。
//
// 仪式闸信任模型（req-gate 同款）：仅做 marker 存在性校验，不校验内容——定档质量
// 由 agora-dispatch-gate skill 规则面负责，本闸只强制「过仪式」这个动作存在。
// 不引入 agora B3 豁免：/tmp、非 git 仓照拦（比 agora 面严是设计本意——本闸拦的是
// 派发仪式缺席，不是落盘位置）。
//
// 存在性判定用抛错型读（readFileSync），禁 existsSync——EACCES 静默 false＝
// fail-close，违背「内错 fail-open」设计。非 ENOENT 读取错误（EACCES/EISDIR/…）
// 一律放行＋无条件留痕。
//
// 拦截面真名（2027-01-02 二进制取证＋真机探针）：subagent 探针实证命中；session 面
// 真名 opencode_session_create＝ELF 内权限 assert action 名（旧假名 session.create
// 探针脱靶静默放行）；automation_create＝spike 日志实证（gate-spike.log；
// 旧形注册表枚举推断被证伪）。agent 字段形按本 harness 工具 schema 实证（session 面 input.agent、
// automation 面 input.action.to.subagent，2027-01-02 真机无证探针实证）。不用 tool.transform：对内建工具未实证。
// 已知盲区（显式接受）：automation code action 运行时 send、shell/CLI 直跑无头
// 会话不经本闸。
//
// Kill switch: DISPATCH_GATE_OFF=1 → setup 注册零 hook（服务级 env，照
// WT_STRATEGY_OFF 惯例，设置后需重启 opencode）。Uninstall = delete the symlink。
// DISPATCH_GATE_DEBUG=1 → PASS 决定追加 gate-debug.log；BLOCK 与错误行无条件落。

import { appendFileSync, mkdirSync, readFileSync } from "node:fs";

// 只读豁免集（文件头常量，可配）：只读不写的委托面免闸
const READ_ONLY_AGENTS = ["explore", "vision"];

// 覆盖名＝运行时真名（证据来源：二进制权限 assert action 名／spike 日志；2027-01-02
// 真机探针实证 subagent 命中、session.create 假名脱靶）
const GATED_TOOLS = new Set(["subagent", "opencode_session_create", "automation_create"]);

type ToolEvent = { tool?: string; sessionID?: string; input?: Record<string, unknown> };

export default {
  id: "dispatch-gate-enforcer",
  setup(ctx: { tool: { hook(kind: string, fn: (event: ToolEvent) => Promise<void>): unknown } }) {
    if (process.env.DISPATCH_GATE_OFF === "1") return;

    const debug = process.env.DISPATCH_GATE_DEBUG === "1";
    const HOME = (process.env.HOME || "").replace(/\/+$/, "");
    const MARKER_DIR = `${HOME}/.agents-agora-plaza/state/dispatch-gate`;

    // gate 日志：PASS 行 debug 门控；BLOCK 与错误行无条件；一律落盘，绝不写 TTY
    const logF = (line: string) => {
      try {
        mkdirSync(MARKER_DIR, { recursive: true });
        appendFileSync(`${MARKER_DIR}/gate-debug.log`, `${line}\n`);
      } catch {
        // logging is best-effort, never blocks gating
      }
    };

    ctx.tool.hook("execute.before", async (event: ToolEvent) => {
      // spike 记录器（marker 门控诊断仪）：钉在钩子最前端、独立于拦截逻辑——
      // SPIKE marker 在场时无条件留一行工具名＋ISO 时间戳到 gate-spike.log，定案
      // 「execute.before 是否对某面触发」；抛错型读判定，读取异常≠不存在时跳过记录
      // （fail-open），marker 缺席零记录、零行为变化
      try {
        readFileSync(`${MARKER_DIR}/SPIKE`, "utf8");
        appendFileSync(
          `${MARKER_DIR}/gate-spike.log`,
          `[${new Date().toISOString()}] tool=${String(event?.tool || "")}\n`,
        );
      } catch {
        // ENOENT＝marker 缺席；EACCES/EISDIR 等读取异常一律跳过（fail-open）
      }
      let block = "";
      try {
        const tool = String(event?.tool || "").toLowerCase();
        if (!GATED_TOOLS.has(tool)) return;
        const id = event?.sessionID;
        if (!id) return;
        // HOME 缺失＝marker 路径无法锚定：内错 fail-open 放行（否则全量 ENOENT 误判缺席
        // ＝静默 fail-close 死锁，违背本闸不变式——OCR R1）
        if (!HOME) {
          logF(`[${new Date().toISOString()}] error HOME unset, fail-open tool=${tool} id=${id}`);
          return;
        }
        const a: Record<string, unknown> = event?.input && typeof event.input === "object" ? event.input : {};
        // agent 字段提取：automation_create 只认 input.action.to.subagent 字段在场（2027-01-02
        // 真机无证探针实证；不扫 prompt 文本；非 null 非 string 按可写 fail-close，OCR L68），
        // 缺字段＝不属本闸拦截面（返回放行）；其余平名缺省＝空串＝按可写处理（分类 fail-close，与「内错才 fail-open」正交）
        const act = a.action as { to?: unknown } | undefined;
        let agent: string | null;
        if (tool === "automation_create") {
          const to = act?.to;
          if (to && typeof to === "object" && "subagent" in to) {
            const sub = (to as { subagent?: unknown }).subagent;
            agent = sub == null ? null : typeof sub === "string" ? sub : "";
          } else {
            agent = null;
          }
        } else {
          agent = typeof a.agent === "string" ? a.agent : "";
        }
        if (agent === null) {
          if (debug) logF(`[${new Date().toISOString()}] MISS tool=${tool} id=${id} (no action.to.subagent field)`); // 探针留痕：shape 漂移可观测，防误诊为无覆盖
          return;
        }
        if (READ_ONLY_AGENTS.includes(agent.toLowerCase())) return; // 只读豁免
        const marker = `${MARKER_DIR}/${id}.md`;
        let present = false;
        try {
          readFileSync(marker, "utf8"); // 抛错型读；内容不校验（仪式闸信任模型）
          present = true;
        } catch (e) {
          const code = (e as NodeJS.ErrnoException)?.code;
          if (code && code !== "ENOENT") {
            // 内错 fail-open：非「不存在」类错误绝不误拦，无条件留痕一行
            logF(
              `[${new Date().toISOString()}] error marker read failed (code=${code}), fail-open tool=${tool} id=${id}`,
            );
            return;
          }
        }
        if (present) {
          if (debug) logF(`[${new Date().toISOString()}] PASS id=${id} tool=${tool}`);
          return;
        }
        logF(`[${new Date().toISOString()}] BLOCK tool=${tool} id=${id} (no marker)`);
        block =
          `[dispatch-gate] 非 agora 派发面委托被拦（${tool}）：未见派发仪式 marker ${marker}。` +
          `先跑 agora-dispatch-gate skill 三可定档（可验证/可逆/预算→L0–L3），把定档结论写入该 marker 后重试；` +
          `或改走 agora task 面持凭据派发；只读查询类委托直接用 agent=explore/vision 免闸。` +
          `豁免开关 DISPATCH_GATE_OFF=1（服务级 env）。`;
      } catch (e) {
        // evaluation errors must never mis-block a tool call
        logF(`[${new Date().toISOString()}] error gate evaluation failed, fail-open: ${(e as Error)?.message}`);
        return;
      }
      if (block) throw new Error(block);
    });
  },
};
