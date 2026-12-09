// silicon-guard.ts — OpenCode V2 plugin: guard the memory-CLI dangerous face on
// bash/shell commands ①时段闸：maintain --apply 仅限 02:00–02:59（dream 引擎唯一
// 调度窗；角色边界节：普通 agent 禁日常使用，判例 090312-d7d1 并发回写覆盖事故）
// ②旧口拦截：`memory supersede|promote` 是内部适配器旧口，公开面为 retire/promote
// （经验记忆节 退役/升华行）。Pattern copied from git-guard.ts（bash 命令面、分片
// 判定、拦截即教学）。
//
// 拦截面注意：报错文案里避免出现被拦命令的字面形态（echo 回显会二次命中——
// git-guard 2026-12-09 sed 实证同款缺口，fail-close 方向）。
//
// Kill switch: SILICON_GUARD_OFF=1 → setup 注册零 hook（插件惰性）。
// SILICON_GUARD_DEBUG=1 → 评估行落 <TMPDIR||/tmp>/opencode/silicon-guard/debug.log。
// SILICON_GUARD_TEST_HOUR（0-23）为时段闸测试缝；未设用 server 本地时——02:00 调度
// 窗语义须与 dream 引擎同机同 TZ 对齐。

import { appendFileSync, mkdirSync } from "node:fs"

const capFifo = (c, max = 1024) => {
  if (c.size > max) c.delete(c.keys().next().value)
}

export default {
  id: "silicon-guard",
  setup(ctx) {
    if (process.env.SILICON_GUARD_OFF === "1") return;

    const debug = process.env.SILICON_GUARD_DEBUG === "1";
    const LOG_DIR = `${(process.env.TMPDIR || "/tmp").replace(/\/+$/, "")}/opencode/silicon-guard`;

    const logF = (line) => {
      try {
        mkdirSync(LOG_DIR, { recursive: true });
        appendFileSync(`${LOG_DIR}/debug.log`, `${line}\n`);
      } catch {
        // logging is best-effort, never blocks gating
      }
    };
    const dbg = (line) => {
      if (!debug) return;
      logF(`[${new Date().toISOString()}] ${line}`);
    };

    const testHour = Number.parseInt(process.env.SILICON_GUARD_TEST_HOUR ?? "", 10);
    const hourNow = () =>
      Number.isSafeInteger(testHour) && testHour >= 0 && testHour <= 23 ? testHour : new Date().getHours();

    const KILL = `豁免开关 SILICON_GUARD_OFF=1（自担风险并须向用户披露）`;

    const checkFrag = (frag) => {
      const t = frag.trim();
      // 两个 CLI 名都覆盖：silicon-memory（现役）与 semantic-memory（memory.ts 配套旧名）
      if (!/\b(?:silicon|semantic)[-_]memory\b/.test(t)) return "";
      const flags = new Set(t.split(/\s+/).filter((x) => x.startsWith("-")));

      // ① 时段闸：破坏性批处理面仅限 02 时
      if (/\bmaintain\b/.test(t) && flags.has("--apply")) {
        const h = hourNow();
        if (h !== 2) {
          return `[silicon-guard] 记忆库破坏性批处理仅限 02:00–02:59（dream 引擎唯一调度窗，普通 agent 禁日常使用；判例 090312-d7d1 并发回写覆盖事故）。当前本地 ${h} 时——收尾沉淀走 settle，批处理交给 02:00 调度。来源 AGENTS.md 经验记忆节 角色边界。${KILL}`;
        }
      }
      // ② 旧口直调：须匹配「CLI 名 + memory 子命令 + 动词」三段形态，
      // 免伤正确的一级 promote/retire（2026-12-09 设计复核）
      const legacy = /\bmemory\s+(supersede|promote)\b/.exec(t.replace(/^\S*[-_]memory\s+/, ""));
      if (legacy) {
        return `[silicon-guard] memory ${legacy[1]} 是内部适配器旧口，勿直调——公开面：retire（退役标记）与 promote（升华标记）。来源 AGENTS.md 经验记忆节 退役/升华行。${KILL}`;
      }
      return "";
    };

    ctx.tool.hook("execute.before", async (event) => {
      let block = "";
      try {
        const tool = String(event?.tool || "").toLowerCase();
        if (tool !== "bash" && tool !== "shell") return;
        const cmd = event?.input && typeof event.input === "object" ? String(event.input.command || "") : "";
        if (!cmd) return;
        for (const frag of cmd.split(/\r?\n|&&|\|\||;|\||&/)) {
          const hit = checkFrag(frag);
          if (hit) {
            if (debug) logF(`[${new Date().toISOString()}] BLOCK ${String(frag).trim().slice(0, 80)}`);
            block = hit;
            break;
          }
        }
      } catch (e) {
        // evaluation errors must never mis-block a tool call
        logF(`[${new Date().toISOString()}] error evaluation failed, fail-open: ${e?.message}`);
        return;
      }
      if (block) throw new Error(block);
    });
  },
};
