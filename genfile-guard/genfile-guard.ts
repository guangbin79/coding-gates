// genfile-guard.ts — OpenCode V2 plugin: block edit/write to generated files
// (daily/INDEX.md、outputs/、.codegraph)——「手改必丢」生成物的反射弧强制。
// Pattern copied from req-gate-enforcer.ts（coding-gates 房屋模式：V2 plain-object
// default export、execute.before throw 即拦、BUILTIN-ONLY imports、日志落盘不落 TTY）。
//
// 规则源：Work 仓 AGENTS.md 陷阱节（daily/INDEX.md 为生成物勿手改；outputs/ 为交付
// 产物 gitignored；.codegraph 为符号链接不入版控）。拦截即教学：报错指回生成器源头，
// 模型被拦一次即学会，AGENTS.md 无需为禁令占篇幅（2026-12-08 与用户对齐的反射弧方案）。
//
// v1 范围（canary 窄启动，2026-12-08）：只拦上列三类。明确未拦：
// - .omo —— 运行状态且多闸/凭据面驻其内，误伤风险高，待实证再议；
// - .review-loop/ —— 评审证据文件由 agent 亲写，拦截会断评审循环；
// - raw shell（echo/sed/cat > file 绕过 edit/write 工具）—— req-gate 同款已知缺口，
//   规则层 AGENTS.md 是兜底；升级条件：出现实际绕过事故再上 shell 命令面检查。
// - edit/write 之外的工具变体路径（如嵌套 input 形态直接键未命中）—— fail-open
//   （不误拦方向安全），升级条件：出现实际漏拦事故。
//
// Kill switch: GENFILE_GUARD_OFF=1 → setup 注册零 hook（插件惰性）。
// GENFILE_GUARD_DEBUG=1 → 拦截决定落 <TMPDIR||/tmp>/opencode/genfile-guard/guard-debug.log。

import { appendFileSync, mkdirSync } from "node:fs";

type ToolEvent = { tool?: string; input?: Record<string, unknown> };

export default {
  id: "genfile-guard",
  setup(ctx: { tool: { hook(kind: string, fn: (event: ToolEvent) => Promise<void>): unknown } }) {
    if (process.env.GENFILE_GUARD_OFF === "1") return;

    const debug = process.env.GENFILE_GUARD_DEBUG === "1";
    const tmpEnv = process.env.TMPDIR || "";
    const TMP_ROOT = (tmpEnv.startsWith("/") ? tmpEnv : "/tmp").replace(/\/+$/, "");
    const LOG_DIR = `${TMP_ROOT}/opencode/genfile-guard`;

    const logF = (line: string) => {
      try {
        mkdirSync(LOG_DIR, { recursive: true });
        appendFileSync(`${LOG_DIR}/guard-debug.log`, `${line}\n`);
      } catch {
        // logging is best-effort, never blocks gating
      }
    };

    // 词法折叠 "."/".."（req-gate 同款）：outputs/../../x 不得借穿越形态逃闸
    const foldPath = (p: string) => {
      const fold = [];
      for (const s of String(p).replace(/\\/g, "/").split("/")) {
        if (s === "" || s === ".") continue;
        if (s === ".." && fold.length > 0 && fold[fold.length - 1] !== "..") fold.pop();
        else fold.push(s);
      }
      return fold.join("/");
    };

    // 命中返回「为何是生成物」短语，未命中返回空串
    const generatedWhy = (raw: string, folded: string) => {
      const segs = folded.split("/");
      if (segs.includes("outputs")) return "outputs/ 生成物目录";
      // .codegraph 是符号链接：raw 含该段的 ".." 穿越在 fs 语义上仍落其目标内，
      // 按 raw（预折叠）段判定——词汇折叠反而漏拦
      if (String(raw).replace(/\\/g, "/").split("/").includes(".codegraph")) return ".codegraph 生成索引符号链接";
      if (folded === "daily/INDEX.md" || folded.endsWith("/daily/INDEX.md")) return "daily/INDEX.md 索引生成物";
      return "";
    };

    ctx.tool.hook("execute.before", async (event: ToolEvent) => {
      let block = "";
      try {
        const tool = String(event?.tool || "").toLowerCase();
        if (tool !== "edit" && tool !== "write" && tool !== "batch_edit") return;
        const a: Record<string, unknown> = event?.input && typeof event.input === "object" ? event.input : {};
        // batch_edit（Req: BEDIT1, 2026-12-21 接入）：无合法顶层路径键，只信 edits 扫描
        // （防诱饵顶层键短路遮蔽，评审 F1）；任一条命中生成物即拦（取首条命中），
        // 全未命中 → 空串放行，fail-open 方向不变
        const p: string =
          tool === "batch_edit" && Array.isArray(a.edits)
            ? String(
                a.edits
                  .map((e) => (e && typeof e === "object" ? e.path : ""))
                  .find((v) => typeof v === "string" && v && generatedWhy(v, foldPath(v))) || "",
              )
            : ["filePath", "file_path", "path"]
                .map((k) => a[k])
                .find((v): v is string => typeof v === "string" && !!v) || "";
        if (!p) return;
        const why = generatedWhy(p, foldPath(p));
        if (!why) return;
        if (debug) logF(`[${new Date().toISOString()}] BLOCK ${p}`);
        block =
          `[genfile-guard] 生成物勿手改（${why}）：${p} 会被重建覆盖，手改必丢。` +
          `请改源头数据或生成器后重跑生成流程。确需绕过（自担风险并须向用户披露）设 GENFILE_GUARD_OFF=1。`;
      } catch (e) {
        // evaluation errors must never mis-block a tool call
        logF(`[${new Date().toISOString()}] error evaluation failed, fail-open: ${(e as Error)?.message}`);
        return;
      }
      if (block) throw new Error(block);
    });
  },
};
