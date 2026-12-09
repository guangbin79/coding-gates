// git-guard.ts — OpenCode V2 plugin: enforce the Git Worktree 铁律 reflexes on
// bash/shell commands — ①线性历史（禁 merge commit：git merge 须 --ff-only，
// git pull 须 --rebase/-r/--ff-only；--abort/--quit/--continue 裸 merge 不受限）
// ②worktree add 形态（../<REPO>__wt-<TYPE>-<BRIEF>__<MMDDHHMM>[-4位随机]，同级父
// 目录、禁斜杠）③commit message 规范（英文 Conventional Commits；git 生成的
// Merge/Revert 豁免）。规则源：AGENTS.md「Git Worktree 铁律」+ Work 仓「Git 与语言」。
// Pattern copied from genfile-guard.ts / req-gate-enforcer.ts（房屋模式）。
//
// 拦截即教学：报错带正确形态与豁免开关，模型被拦一次即学会。
//
// v1 范围（canary 窄启动，2026-12-09）：只扫 bash/shell 的 command 字符串，按
// 分行与 ;|& 切片后逐片正则判定。已知缺口：
// - 引号字符串字面量误命中（如 echo 含 "git merge main" 的文案）→ fail-close
//   方向（误拦安全），升级条件：实际误拦事故再加引号感知；
// - 嵌套子壳/别名/函数封装绕过 → fail-open，升级条件：实际绕过事故；
// - edit/write 文件面不在本闸（req-gate/genfile-guard 各管其面）。
//
// Kill switch: GIT_GUARD_OFF=1 → setup 注册零 hook（插件惰性）。
// GIT_GUARD_DEBUG=1 → 拦截决定落 <TMPDIR||/tmp>/opencode/git-guard/guard-debug.log。

import { appendFileSync, mkdirSync } from "node:fs";

export default {
  id: "git-guard",
  setup(ctx) {
    if (process.env.GIT_GUARD_OFF === "1") return;

    const debug = process.env.GIT_GUARD_DEBUG === "1";
    const tmpEnv = process.env.TMPDIR || "";
    const TMP_ROOT = (tmpEnv.startsWith("/") ? tmpEnv : "/tmp").replace(/\/+$/, "");
    const LOG_DIR = `${TMP_ROOT}/opencode/git-guard`;

    const logF = (line) => {
      try {
        mkdirSync(LOG_DIR, { recursive: true });
        appendFileSync(`${LOG_DIR}/guard-debug.log`, `${line}\n`);
      } catch {
        // logging is best-effort, never blocks gating
      }
    };

    const KILL = `豁免开关 GIT_GUARD_OFF=1（自担风险并须向用户披露）`;
    const LINEAR = `线性历史铁律：禁 merge commit——git merge 须带 --ff-only（改历史整合用 rebase）；git pull 须带 --rebase/-r 或 --ff-only；--abort/--quit/--continue 不受限。来源 AGENTS.md「Git Worktree 铁律」。`;
    const WT_RULE = `worktree 铁律：须 ../\${REPO}__wt-\${TYPE}-\${BRIEF}__\${MMDDHHMM}[-4位随机]，签出于仓库同级父目录、路径禁斜杠。`;

    // -b/-B/--prefix 后跟一个值参数，取路径时须连值一起跳过
    const VALUE_FLAGS = new Set(["-b", "-B", "--prefix"]);

    // 单片判定：命中返回报错文案，否则空串
    const checkFrag = (frag) => {
      const t = frag.trim();
      if (!/\bgit\s+(merge|pull|worktree\s+add|commit)\b/.test(t)) return "";

      const flags = new Set(t.split(/\s+/).filter((x) => x.startsWith("-")));

      if (/\bgit\s+merge\b/.test(t)) {
        // 裸 git merge＝打 usage，无合并行为，放行
        if (!/\bgit\s+merge\s+\S/.test(t)) return "";
        if (!["--ff-only", "--abort", "--quit", "--continue", "-h", "--help"].some((f) => flags.has(f))) {
          return `[git-guard] ${LINEAR}实际命令片段：${t}。${KILL}`;
        }
      }
      if (/\bgit\s+pull\b/.test(t)) {
        if (!["--ff-only", "--rebase", "-r", "-h", "--help"].some((f) => flags.has(f))) {
          return `[git-guard] ${LINEAR}实际命令片段：${t}。${KILL}`;
        }
      }
      if (/\bgit\s+commit\b/.test(t)) {
        // ③ commit message 规范：仅校验 -m/--message 引号或单词值；-F 文件与无 -m
        //（--amend 复用等）fail-open 不校验（升级条件：出现实际漏拦事故）
        const om = /(?:^|\s)-\w*m(?:\s+|--)\s*(?:"([^"]*)"|'([^']*)'|(\S+))/.exec(t);
        const msg = om ? (om[1] ?? om[2] ?? om[3] ?? "") : "";
        if (
          msg &&
          !/^(Merge|Revert)\b/i.test(msg) &&
          !/^(feat|fix|docs|test|refactor|style|perf|build|ci|chore|revert)(\([^)]*\))?!?:\s?\S/i.test(msg)
        ) {
          return `[git-guard] commit message 须英文 Conventional Commits（type(scope)?: subject）：实际「${msg}」。git 生成的 Merge/Revert 豁免。${KILL}`;
        }
      }
      if (/\bgit\s+worktree\s+add\b/.test(t)) {
        const toks = t.split(/\s+/);
        const ai = toks.findIndex((x) => x === "add");
        let path = "";
        for (let i = ai + 1; i < toks.length; i++) {
          const x = toks[i];
          if (x.startsWith("-")) {
            if (VALUE_FLAGS.has(x)) i++; // 连旗标值一起跳
            continue;
          }
          path = x;
          break;
        }
        if (!path) return ""; // 无路径 token（异常形态）不拦，交 git 自身报错
        if (!path.startsWith("../")) {
          return `[git-guard] ${WT_RULE}实际路径：${path}（须以 ../ 相对形态）。${KILL}`;
        }
        const name = path.slice(3);
        if (name.includes("/")) {
          return `[git-guard] ${WT_RULE}实际路径：${path}（禁含斜杠）。${KILL}`;
        }
        if (!/^.+__wt-.+__[0-9]{8}(-[A-Za-z0-9]{4})?$/.test(name)) {
          return `[git-guard] ${WT_RULE}实际命名：${name}。${KILL}`;
        }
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
        // 按换行与 ;|& 切片逐片判定；|| 优先于 |（正则交替序保证）
        for (const frag of cmd.split(/\r?\n|&&|\|\||;|\||&/)) {
          const hit = checkFrag(frag);
          if (hit) {
            if (debug) logF(`[${new Date().toISOString()}] BLOCK ${t0(frag)}`);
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

const t0 = (s) => String(s).trim().slice(0, 80);
