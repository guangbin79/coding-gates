// sdd-plan-gate.ts — OpenCode V2 plugin: gate edit/write/batch_edit landing in docs/superpowers/plans/*.md
// （writing-plans 计划 Dispatch 字段写时校验闸）。hook 只拿 diff：edit/batch_edit 读现文件模拟替换、write 取
// content，终态 materialize 临时文件（用完即删）调 $BIN/sdd-lint，违规＝拦截＋findings 原文回会话；/sdd-lint
// 命令是同一 linter 的会话薄入口。Pattern copied from genfile-guard.ts（execute.before throw 即拦、
// BUILTIN-ONLY imports → symlink 部署合法〔plugin-deployment/topology〕、fail-open 不误拦方向安全）。
// SDD_PLAN_GATE_OFF=1 零 hook；SDD_PLAN_GATE_LINT 测试缝（缺省 ~/.local/bin/sdd-lint，AGENTS_MD_LINT_CMD 同款）。

import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";

type ToolEvent = { tool?: string; input?: Record<string, unknown> };
type Spec = Record<string, unknown>;

export default {
  id: "sdd-plan-gate",
  setup(ctx: { tool: { hook(kind: string, fn: (event: ToolEvent) => Promise<void>): unknown } }) {
    if (process.env.SDD_PLAN_GATE_OFF === "1") return;

    const LINT = process.env.SDD_PLAN_GATE_LINT || `${process.env.HOME}/.local/bin/sdd-lint`;
    const LOG_DIR = `${(process.env.TMPDIR || "/tmp").replace(/\/+$/, "")}/opencode/sdd-plan-gate`;

    // 词法折叠 "."/".."（genfile-guard 同款）后判 **/docs/superpowers/plans/*.md：穿越不逃闸
    const planWhy = (raw: string) => {
      const fold: string[] = [];
      for (const s of String(raw).replace(/\\/g, "/").split("/")) {
        if (s === "" || s === ".") continue;
        if (s === ".." && fold.length > 0 && fold[fold.length - 1] !== "..") fold.pop();
        else fold.push(s);
      }
      return /(^|\/)docs\/superpowers\/plans\/[^/]+\.md$/.test(fold.join("/"));
    };

    // edit 替换模拟（单次/replaceAll）；oldString 缺失或未命中 → null（fail-open，工具自身将报错）
    const applyEdit = (cur: string, e: Spec) => {
      if (typeof e.oldString !== "string" || typeof e.newString !== "string") return null;
      const i = cur.indexOf(e.oldString);
      if (i < 0) return null;
      return e.replaceAll === true
        ? cur.split(e.oldString).join(e.newString)
        : cur.slice(0, i) + e.newString + cur.slice(i + e.oldString.length);
    };

    // 终态 materialize→lint（write 取 content；edit 系读现文件顺序模拟）。返回 findings（空串＝放行）
    const lintFinal = (rawPath: string, specs: Spec[]) => {
      let final = "";
      if (specs.length === 1 && "content" in specs[0]) {
        final = typeof specs[0].content === "string" ? (specs[0].content as string) : "";
      } else {
        let cur: string;
        try {
          cur = readFileSync(rawPath.startsWith("/") ? rawPath : resolve(rawPath), "utf8"); // cwd-relative（agents-md-guard S10 同款）
        } catch {
          return ""; // 读不到现文件（新文件/相对路径异 cwd）：工具自身将报错，无终态可拦 fail-open
        }
        for (const e of specs) {
          const next = applyEdit(cur, e);
          if (next === null) return ""; // oldString 未命中：同上 fail-open
          cur = next;
        }
        final = cur;
      }
      mkdirSync(LOG_DIR, { recursive: true });
      const dir = mkdtempSync(`${LOG_DIR}/mz-`);
      try {
        const tmp = `${dir}/plan.md`;
        writeFileSync(tmp, final);
        const r = spawnSync(LINT, [tmp], { timeout: 10_000, maxBuffer: 8 * 1024 * 1024, killSignal: "SIGKILL" });
        const absent = !!r.error && /ENOENT|EACCES/i.test(String(r.error.message)); // lint 不在场 → 放行
        return absent || r.status === 0 ? "" : `${String(r.stdout ?? "")}\n${String(r.stderr ?? "")}`.trim();
      } finally {
        rmSync(dir, { recursive: true, force: true }); // 用完即删
      }
    };

    ctx.tool.hook("execute.before", async (event: ToolEvent) => {
      let block = "";
      try {
        const tool = String(event?.tool || "").toLowerCase();
        if (tool !== "edit" && tool !== "write" && tool !== "batch_edit") return;
        const a: Record<string, unknown> = event?.input && typeof event.input === "object" ? event.input : {};
        // batch_edit 只信 edits 扫描（防诱饵顶层键短路遮蔽，genfile-guard F1 同款）；同文件多条 edits 合并一次模拟
        const hits = new Map<string, Spec[]>();
        const add = (p: unknown, spec: Spec) => {
          if (typeof p !== "string" || !p || !planWhy(p)) return;
          const list = hits.get(p) || [];
          list.push(spec);
          hits.set(p, list);
        };
        if (tool === "batch_edit" && Array.isArray(a.edits)) {
          for (const e of a.edits) if (e && typeof e === "object") add((e as Spec).path, e as Spec);
        } else {
          const p = ["filePath", "file_path", "path"].map((k) => a[k]).find((v) => typeof v === "string" && !!v) || "";
          add(
            p,
            tool === "write"
              ? { content: a.content }
              : { oldString: a.oldString, newString: a.newString, replaceAll: a.replaceAll },
          );
        }
        if (hits.size === 0) return;
        const findings: string[] = [];
        for (const [p, specs] of hits) {
          const f = lintFinal(p, specs);
          if (f) findings.push(`${p}:\n${f}`);
        }
        if (findings.length) {
          block =
            `[sdd-plan-gate] 计划文档 Dispatch 校验未过，写入已拦截。sdd-lint findings 原文：\n${findings.join("\n---\n")}\n` +
            `修复上述违规后重试；确需绕过（自担风险并须向用户披露）设 SDD_PLAN_GATE_OFF=1。`;
        }
      } catch {
        return; // evaluation errors must never mis-block a tool call（fail-open）
      }
      if (block) throw new Error(block);
    });
  },
};
