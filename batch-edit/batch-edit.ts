// batch-edit.ts — OpenCode V2 plugin: code mode 批量精确文本编辑工具 batch_edit。
// 规则源：2026-12-21 会话实证——code mode 目录无内置 edit/write（execute 内调不到直连工具），
// 多文件多处置改逐次 edit 一次往返耗一轮 token；Anthropic PTC 同构空白、生态无成熟插件
// （0★实验品或绕权限门），经用户逐点确认自建：本文件 + genfile-guard/req-gate-enforcer
// 工具名补丁（batch_edit 纳入两守卫的 edit/write 匹配，不留绕行后门）。
// Req: BEDIT1（门记录 /tmp/opencode/req-gate/ses_d68aa47f4ffeS3ZiZXcStUxGEf.md）
//
// 语义（对齐原生 edit 工具）：
// - oldString→newString 精确文本锚定（无行号模式——行号随批内前序编辑漂移，设计定稿排除）
// - 唯一性强制：多命中且未显式 replaceAll → 该条报错（二义即拒，失败方向为「不落盘」）
// - 两阶段原子：全批校验（只读）通过才落盘；任一条失败零写入，逐条报错
// - 同文件多条按序应用（后者见前者结果），不同文件并行写（各一次 writeFileSync）
// - 行尾保留：文件 CRLF 而锚 LF 时宽容重试（\n→\r\n 再匹配）；newString 按文件行尾风格写入
// - 宽容匹配对齐原生 edit：精确未命中先试排版变体等长折叠（引号/破折号/空格族 →ASCII），
//   折叠命中区间经等长 index 直接回映射原文替换
//   shortcut: 行尾空白剥除匹配未做（非等长改动，index 映射失效），失败即报错可重试；高频受阻再补。
//   symlink 越界已挡（realpath 复检，评审 F2）；六守卫批量路径取首条记资格/账本（多文件
//   逐条留待需要再扩，见各守卫补丁注释）。
// - 限额：edits ≤ 100/批；单文件 ≤ 1MB；路径越出 workspace 整批拒绝（含 symlink realpath 复检）
// - 输出紧凑：`applied N/M` + 逐条 path:line；绝不 throw（fail-open，对齐 memory.ts 工具面）
//
// 注册形态：plain object {id, setup(ctx)}（对齐 config-restart-nudge）；BUILTIN-ONLY imports
// （经 symlink 挂入 ~/.config/opencode/plugins/，realpath 落 dotfiles，无 node_modules，仅 node:*）。
// 变更生效须 `opencode service restart`（TUI 重启不重载 server，config-restart-nudge 会提醒）。
// 触发渠道：工具 description 自述（≥3 处编辑或多文件改动优先）；经用户裁决不写 AGENTS.md 条目
// （具体插件工具不属行为准则）。
//
// Kill switch: BATCH_EDIT_OFF=1 → 不注册（插件惰性）。
// 测试缝：BATCH_EDIT_ROOT 覆盖 workspace 根（e2e 注入 tmp 根）；直接 import 本文件 +
//   假 ctx {tool:{transform}} 捕获工具定义调用 execute，无需 opencode 运行时。
//   同仓冒烟 batch-edit.test.ts（bun 运行，全绿，断言数随 A 系列增长）；守卫联动 test-guards.ts
//   （2026-12-21 全绿 10 断言，六守卫补丁验收，存 /tmp/opencode/batch-edit/）。

import { appendFileSync, mkdirSync, readFileSync, realpathSync, statSync, writeFileSync } from "node:fs";
import { resolve as pathResolve, sep as pathSep, join } from "node:path";
import { homedir } from "node:os";

type Edit = { oldString?: unknown; newString?: unknown; replaceAll?: boolean };
type ToolDef = { name: string; description: string; input: unknown; execute: (input: unknown) => Promise<unknown> };
type HookEvent = {
  tool?: string;
  sessionID?: string;
  input?: Record<string, unknown>;
  result?: { content?: unknown } | string;
};
type Ctx = {
  tool: {
    transform?(fn: (editor: { add(tool: ToolDef): unknown }) => void): unknown;
    hook?(kind: string, fn: (event: HookEvent) => Promise<void>): unknown;
  };
  location?: { project?: { directory?: string }; directory?: string };
  project?: { directory?: string };
  directory?: string;
  worktree?: string;
};

const MAX_EDITS = 100;
// 审计行单路径截断上限（PATH_MAX 量级；hook 见到的是校验前的原始输入，须与 MAX_EDITS 一道兜住行大小）
const MAX_LOG_PATH = 4096;
const MAX_FILE_BYTES = 1_000_000;
const MAX_REPORT_LINES = 40;

// 排版变体折叠：逐字符等长映射（替换区间 index 在原文同样有效）
const fold = (s: string) =>
  s.replace(
    /[\u2018\u2019\u201a\u201c\u201d\u201e\u2013\u2014\u2212\u00a0\u2000-\u200a\u202f\u205f\u3000\ufeff]/g,
    (c) => {
      if (c === "\u201c" || c === "\u201d" || c === "\u201e") return '"';
      if (c >= "\u2018" && c <= "\u201a") return "'";
      if (c === "\u2013" || c === "\u2014" || c === "\u2212") return "-";
      return " "; // nbsp/窄空格族/BOM → 普通空格
    },
  );

const findAll = (content: string, needle: string) => {
  const hits = [];
  for (let i = content.indexOf(needle); i !== -1; i = content.indexOf(needle, i + needle.length)) hits.push(i);
  return hits;
};

const replaceAt = (s: string, i: number, len: number, ins: string) => s.slice(0, i) + ins + s.slice(i + len);

const lineOf = (content: string, idx: number) => content.slice(0, idx).split("\n").length;

// 单条编辑对一份内存内容应用；返回 {content, line, count} 或 {error}
type ApplyOk = { error?: undefined; content: string; line: number };
type ApplyErr = { error: string; content?: undefined; line?: undefined };
const applyOne = (content: string, edit: Edit): ApplyOk | ApplyErr => {
  const oldS = edit.oldString;
  const newS = edit.newString;
  if (typeof oldS !== "string" || oldS === "") return { error: "oldString must be a non-empty string" };
  if (typeof newS !== "string") return { error: "newString must be a string" };
  let hits = findAll(content, oldS);
  let needle = oldS;
  if (!hits.length) {
    // 回退序（评审 F4）：CRLF 强转精确 → 强转折叠 → 原锚精确（冗余无害）→ 原锚折叠——
    // 强转 needle 不得反噬混合行尾文件的折叠匹配
    const cands = [];
    if (content.includes("\r\n") && oldS.includes("\n")) cands.push(oldS.replace(/\r?\n/g, "\r\n"));
    cands.push(oldS);
    for (const cand of cands) {
      hits = findAll(content, cand);
      if (hits.length) {
        needle = cand;
        break;
      }
      const fh = findAll(fold(content), fold(cand));
      if (fh.length) {
        hits = fh; // 等长折叠：index 回映射原文有效
        needle = cand;
        break;
      }
    }
  }
  if (!hits.length) return { error: "oldString not found" };
  if (hits.length > 1 && edit.replaceAll !== true)
    return { error: `oldString matched ${hits.length} times (add surrounding context or set replaceAll)` };
  const newWrite = content.includes("\r\n") ? newS.replace(/\r?\n/g, "\r\n") : newS;
  const line = lineOf(content, hits[0]);
  let out = content;
  if (edit.replaceAll === true) {
    for (let i = hits.length - 1; i >= 0; i--) out = replaceAt(out, hits[i], needle.length, newWrite);
  } else {
    out = replaceAt(out, hits[0], needle.length, newWrite);
  }
  return { content: out, line };
};

export default {
  id: "batch-edit",
  setup(ctx: Ctx) {
    if (process.env.BATCH_EDIT_OFF === "1") return;
    if (typeof ctx?.tool?.transform !== "function") return; // 无 transform 面的运行时：不注册

    // workspace 根：memory.ts 同款读取链（2026-12-21 实证 stable ctx 形态），cwd/env 兜底
    const c = ctx;
    const root =
      c?.location?.project?.directory ??
      c?.location?.directory ??
      c?.project?.directory ??
      c?.directory ??
      c?.worktree ??
      process.env.BATCH_EDIT_ROOT ??
      process.cwd();
    // realpath 根（评审 F2）：root 自身含 symlink 时词法 containment 会误判，realpath 对齐
    let realRoot = root;
    try {
      realRoot = realpathSync(root);
    } catch {}

    const absOf = (p: string) => {
      const abs = pathResolve(root, p);
      return abs === root || abs.startsWith(root + pathSep) ? abs : null; // 越出 workspace
    };

    const runBatch = (input: { edits?: unknown }) => {
      const edits = input?.edits;
      if (!Array.isArray(edits) || edits.length === 0) return "error: edits must be a non-empty array";
      if (edits.length > MAX_EDITS) return `error: too many edits (${edits.length} > ${MAX_EDITS}); split the batch`;
      const failures = [];
      const groups = new Map<
        string,
        { rel: string; edits: Array<{ e: Edit; idx: number }>; done: Array<{ idx: number; line?: number }> }
      >(); // abs -> 条目
      for (let idx = 0; idx < edits.length; idx++) {
        const e = edits[idx]; // 元素 shape 校验在下方守卫内逐项 typeof 检查，模型可控输入不信类型断言
        const tag = `[${idx}]`;
        if (!e || typeof e !== "object" || Array.isArray(e)) {
          failures.push(`${tag} edit must be an object`);
          continue;
        }
        if (typeof e.path !== "string" || e.path === "") {
          failures.push(`${tag} missing path`);
          continue;
        }
        const abs = absOf(e.path);
        if (!abs) {
          failures.push(`${tag} ${e.path}: path escapes workspace`);
          continue;
        }
        let g = groups.get(abs);
        if (!g) {
          g = { rel: e.path, edits: [], done: [] };
          groups.set(abs, g);
        }
        g.edits.push({ e, idx });
      }
      // 校验阶段（只读）：同文件按序应用进内存，跨组独立；任一失败整批不落盘
      const pending = []; // {abs, content}
      for (const [abs, g] of groups) {
        try {
          if (statSync(abs).size > MAX_FILE_BYTES) {
            for (const { idx } of g.edits) failures.push(`[${idx}] ${g.rel}: file exceeds ${MAX_FILE_BYTES} bytes`);
            continue;
          }
          // symlink 复检（评审 F2）：词法折叠挡不住 workspace 内符号链接指向外部——realpath 后再验
          const real = realpathSync(abs);
          if (real !== realRoot && !real.startsWith(realRoot + pathSep)) {
            for (const { idx } of g.edits) failures.push(`[${idx}] ${g.rel}: resolves outside workspace via symlink`);
            continue;
          }
        } catch {
          for (const { idx } of g.edits) failures.push(`[${idx}] ${g.rel}: file not found`);
          continue;
        }
        let content: string;
        try {
          content = readFileSync(abs, "utf8");
        } catch (e) {
          for (const { idx } of g.edits) failures.push(`[${idx}] ${g.rel}: read failed (${(e as Error)?.message})`);
          continue;
        }
        let ok = true;
        for (const { e, idx } of g.edits) {
          const r = applyOne(content, e);
          if (r.error !== undefined) {
            // applyOne 错误串恒非空字面量，与原 truthy 判定等价
            failures.push(`[${idx}] ${g.rel}: ${r.error}`);
            ok = false;
            break; // 同文件后序编辑以先前结果为锚，前序失败则后序不可判，如实不评
          }
          content = r.content; // error 路径已 break，此分支 r 恒为 ApplyOk
          g.done.push({ idx, line: r.line });
        }
        if (ok) pending.push({ abs, content });
      }
      const total = edits.length;
      if (failures.length) return `applied 0/${total} (atomic: nothing written)\n${failures.join("\n")}`;
      // 写入阶段：跨文件并行，逐文件一次写
      return Promise.all(
        pending.map(async (f) => {
          try {
            writeFileSync(f.abs, f.content);
            return null;
          } catch (e) {
            return `${f.abs}: write failed (${(e as Error)?.message})`;
          }
        }),
      ).then((errs) => {
        const writeErrs = errs.filter(Boolean);
        if (writeErrs.length) {
          // 写阶段逐文件尽力而为（评审 F3）：部分失败须如实报已写/未写，不谎称整批未落盘
          const written = pending.length - writeErrs.length;
          return `error: write phase partial — ${written}/${pending.length} files written（校验原子性不覆盖写阶段）\n${writeErrs.join("\n")}`;
        }
        const lines = [`applied ${total}/${total}`];
        for (const [, g] of groups) for (const d of g.done) lines.push(`[${d.idx}] ${g.rel}:${d.line}`);
        const shown = lines.slice(0, MAX_REPORT_LINES + 1).join("\n");
        return lines.length > MAX_REPORT_LINES + 1 ? `${shown}\n…+${lines.length - MAX_REPORT_LINES - 1} more` : shown;
      });
    };

    // 自观测接口（Req: BEDIT1 二轮）：execute.after 记 JSONL 审计行——只记路径/计数/结果，
    // 不记 oldString/newString 内容（隐私立场同 agora 拒绝审计）；路径整体 fold 到纯 ASCII（含非 ASCII→?），
    // 控制字符压平（F49 S-2 先例：模型可控字段恰一行不可伪造）。fail-open：日志失败静默吞，绝不影响工具返回。
    // 落点 ${XDG_STATE_HOME:-~/.local/state}/opencode/batch-edit/log.jsonl。
    // Kill switch: BATCH_EDIT_LOG_OFF=1 → 不注册观测 hook（BATCH_EDIT_OFF=1 时整体不注册）。
    // reason 归桶：报文→机械可统计枚举（优先级自上而下）；明细行取首条，成功行 path:N（:数字 结尾）不算明细
    const reasonOf = (raw: string, editList: unknown) => {
      // 明细行内嵌模型可控 path（runBatch 原样拼接）：换行 path 先以输入真值折单行（files 字段同款消毒），防拆行伪造/掩蔽明细
      let t = raw;
      for (const e of Array.isArray(editList) ? editList : [])
        if (typeof e?.path === "string" && /[\r\n]/.test(e.path))
          t = t.split(e.path).join(e.path.replace(/[^\x20-\x7e]/g, "?"));
      if (/^error: write phase partial /.test(t)) return "write_partial";
      const dl = t.split("\n").find((l) => /^\[\d+\] /.test(l) && !/:\d+$/.test(l));
      if (!dl)
        return /^error: edits must be a non-empty array/.test(t)
          ? "empty_edits"
          : /^error: too many edits/.test(t)
            ? "too_many"
            : /^applied \d+\/\d+/.test(t)
              ? "ok"
              : "unparsed";
      const r = dl.replace(/^\[\d+\] /, "").replace(/^.*?: /, "");
      if (/matched \d+ times/.test(r)) return "ambiguous";
      if (r === "oldString not found") return "not_found";
      if (r === "file not found") return "file_not_found";
      if (/^read failed/.test(r)) return "read_failed";
      if (r.includes("exceeds")) return "too_large";
      if (r.includes("resolves outside workspace")) return "symlink_escape";
      if (r.includes("escapes workspace")) return "escapes";
      if (/^edit must be/.test(r)) return "bad_shape";
      if (r === "missing path") return "missing_path";
      return "other";
    };
    if (process.env.BATCH_EDIT_LOG_OFF !== "1" && typeof ctx?.tool?.hook === "function") {
      ctx.tool.hook("execute.after", async (event: HookEvent) => {
        try {
          if (event?.tool !== "batch_edit") return;
          const a: Record<string, unknown> = event?.input && typeof event.input === "object" ? event.input : {};
          const edits = Array.isArray(a.edits) ? a.edits : [];
          const files = edits
            .slice(0, MAX_EDITS)
            .map((e) =>
              e && typeof e === "object" && typeof e.path === "string"
                ? e.path.slice(0, MAX_LOG_PATH).replace(/[^\x20-\x7e]/g, "?")
                : "?",
            )
            .filter((p) => p !== "");
          const resultText = (() => {
            const r = event?.result;
            if (r && typeof r === "object") {
              if (typeof r.content === "string") return r.content;
              // v2 真 shape：content 为块数组 [{type:"text",text:"..."}]，取首 text 块
              const b = Array.isArray(r.content)
                ? r.content.find((c) => c?.type === "text" && typeof c.text === "string")
                : undefined;
              return b ? b.text : "";
            }
            return typeof r === "string" ? r : "";
          })();
          // 报文锚定解析：明细行（writeErrs abs 路径，模型可控）可能偶含 "applied N/M"，故双正则都锚字符串头
          const m =
            resultText.match(/^applied (\d+)\/(\d+)/) ??
            resultText.match(/^error: write phase partial — (\d+)\/(\d+) files written/);
          const row = {
            ts: new Date().toISOString(),
            sid: String(event?.sessionID ?? ""),
            edits: edits.length,
            // 单位注意：非 partial 行＝已应用编辑数；partial 行＝已写文件数（报文 N/M files written），分析勿混用
            applied: m ? Number(m[1]) : null, // null＝报文未解析（shape 漂移可从日志发现，区别于真实 0）
            appliedTotal: m ? Number(m[2]) : null, // 报文分母：非 partial＝编辑总数；partial＝待写文件数（partial 行可还原 N/M）
            partial: /^error: write phase partial /.test(resultText), // 锚字符串头：明细行（模型可控路径）防误 flag
            reason: reasonOf(resultText, edits),
            files,
          };
          const stateDir = process.env.XDG_STATE_HOME?.startsWith("/")
            ? process.env.XDG_STATE_HOME
            : join(homedir(), ".local/state");
          const d = join(stateDir, "opencode", "batch-edit");
          mkdirSync(d, { recursive: true });
          appendFileSync(join(d, "log.jsonl"), `${JSON.stringify(row)}\n`);
        } catch {
          // 观测失败绝不影响工具调用（fail-open，兄弟插件同款纪律）
        }
      });
    }

    ctx.tool.transform((editor) => {
      editor.add({
        name: "batch_edit",
        description:
          "多文件/多处编辑首选：一次调用完成任意文件数的多处精确替换（oldString→newString 锚定，二义即拒），替代逐次 edit——N 处编辑从 N 轮往返塌缩为 1 轮，凡 ≥2 处编辑或跨文件改动即用本工具。" +
          "两阶段原子：任一失败整批零写入并逐条报错。输入示例：edits:[{path:'a.ts',oldString:'foo()',newString:'foo(1)'}," +
          "{path:'b.ts',oldString:'bar',newString:'baz',replaceAll:true}]。与 edit/write 同受全部守卫闸约束。",
        input: {
          type: "object",
          additionalProperties: false,
          properties: {
            edits: {
              type: "array",
              description: "编辑清单；同文件多条按序应用，不同文件并行",
              items: {
                type: "object",
                additionalProperties: false,
                properties: {
                  path: { type: "string", description: "文件路径（workspace 内）" },
                  oldString: { type: "string", description: "待替换的精确原文（须唯一命中，除非 replaceAll）" },
                  newString: { type: "string", description: "替换后的文本" },
                  replaceAll: { type: "boolean", description: "替换全部命中（默认 false，仅唯一命中）" },
                },
                required: ["path", "oldString", "newString"],
              },
            },
          },
          required: ["edits"],
        },
        execute: (input) =>
          Promise.resolve()
            .then(() => runBatch(input as { edits?: unknown }))
            .then((r) => ({ content: String(r) })),
      });
    });
  },
};
