// git-guard.ts — OpenCode V2 plugin: enforce Git reflexes on bash/shell commands
// ①线性历史：git merge 须 --ff-only 或 --squash（2026-12-09 用户裁定：多 agent 并行
//   开发以 squash 整合；--abort/--quit/--continue 裸 merge 不受限），git pull 须
//   --rebase/-r 或 --ff-only ②worktree add 形态：../<REPO>__wt-<TYPE>-<BRIEF>__<MMDDHHMM>
//   [-4位随机]，同级父目录、禁斜杠（v2.5 增原生 worktree_create 工具面拦截：Code Mode
//   execute 代码文本启发式——内置工具落位 opencode 内部存储＝非同级，拦＋教走 shell）
//   ③commit message：英文 Conventional Commits——
//   全命令面检查（-m 值可跨行，分片会切碎引号误拦，2026-12-09 实证）④worktree janitor：
//   execute.before 观测本会话 worktree add（after 对 bash 面未实证触发——2026-12-09 实弹
//   janitor 静默失效根因；before 已被 merge 探针实证），空闲巡检——树净（除自噪声）∧ 分支
//   树与主干 HEAD 树一致（git diff --quiet，对 squash 鲁棒）→ 自动 remove --force +
//   branch -D（树一致才 -D，零内容丢失）；否则 nudge 催办（30min 冷却）。注册时
//   worktree 尚未创建 → pendingCreation 10min 宽限。
// 规则源：AGENTS.md「Git Worktree 铁律」+ Work 仓「Git 与语言」。
// Pattern copied from settle-auto.ts / review-loop-trigger.ts（空闲门＋代跑 CLI）。
//
// 拦截即教学：报错带正确形态与豁免开关。
//
// 已知缺口（v1）：
// - janitor 进程内存跟踪——重启清零，重启前创建的 worktree 不再被跟踪（升级方向：
//   空闲时 git worktree list 全扫＋活跃会话目录排除）；
// - janitor 主干基线取 main 仓 HEAD——主会话若停在非默认分支，树一致判定基线漂移
//   （nudge 兜底，不误删）；
// - 命令文本启发式：引号字面量含违规形态会误拦（fail-close，2026-12-09 sed 实证），
//   子壳/别名封装可绕过（fail-open）——升级条件：实际事故。
// - add 闸 fail-open 面：commit -a 隐式暂存、目录级 add、子壳/空格引号/pathspec 魔法——
//   升级条件：实际漏拦事故。仓子目录 cwd 漂移已收敛（v2.4 cd 前缀静态锚，ag-276e7d）；
//   子壳内 cd/变量 cd 仍盲，经 anchor-miss/anchor-fallback dbg 可观测。
//
// Kill switch: GIT_GUARD_OFF=1 → setup 注册零 hook（插件惰性）。
// GIT_GUARD_DEBUG=1 → 评估行落 <TMPDIR||/tmp>/opencode/git-guard/guard-debug.log。
// GIT_GUARD_IDLE_MIN_S（默认 10）、GIT_GUARD_NUDGE_COOLDOWN_S（默认 1800）为 e2e 缝。

import { execFile } from "node:child_process"
import { appendFileSync, existsSync, mkdirSync, readFileSync, statSync } from "node:fs"
import { resolve } from "node:path"

const capFifo = (c, max = 1024) => {
  if (c.size > max) c.delete(c.keys().next().value)
}

export default {
  id: "git-guard",
  setup(ctx) {
    if (process.env.GIT_GUARD_OFF === "1") return;

    const debug = process.env.GIT_GUARD_DEBUG === "1";
    const IDLE_MIN_MS = (() => {
      const n = Number.parseInt(process.env.GIT_GUARD_IDLE_MIN_S ?? "", 10);
      return Number.isSafeInteger(n) && n >= 0 ? n * 1000 : 10_000;
    })();
    const NUDGE_COOLDOWN_MS = (() => {
      const n = Number.parseInt(process.env.GIT_GUARD_NUDGE_COOLDOWN_S ?? "", 10);
      return Number.isSafeInteger(n) && n >= 0 ? n * 1000 : 1_800_000;
    })();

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
    const dbg = (line) => {
      if (!debug) return;
      logF(`[${new Date().toISOString()}] ${line}`);
    };

    const KILL = `豁免仅服务级生效：opencode serve 进程 env 设 GIT_GUARD_OFF=1 并重启服务（全部 git 闸失效，自担风险并须向用户披露）；常规解法＝按上述指引清理文件后重试`;
    const LINEAR = `[guard-v2.3] 线性历史铁律：禁 merge commit——git merge 须带 --ff-only 或 --squash（squash 整合不产生合并提交）；git pull 须带 --rebase/-r 或 --ff-only；--abort/--quit/--continue 不受限。来源 AGENTS.md「Git Worktree 铁律」（2026-12-09 用户裁定：多 agent 并行开发以 squash 整合）。`;
    const WT_RULE = `worktree 铁律：须 ../\${REPO}__wt-\${TYPE}-\${BRIEF}__\${MMDDHHMM}[-4位随机]，签出于仓库同级父目录、路径禁斜杠。`;
    const WT_NATIVE = `[guard-v2.5] worktree 铁律：opencode 内置 worktree_create 落位在 opencode 内部存储（非主仓同级父目录），禁用——请改走 shell 面按上述铁律形态创建 worktree（命令面守卫可见、janitor 可代管）。2026-12-16 漏拦事故：worktree_create 经 Code Mode execute 内联绕过命令面守卫。`;

    // -b/-B/--prefix 后跟一个值参数，取路径时须连值一起跳过
    const VALUE_FLAGS = new Set(["-b", "-B", "--prefix"]);
    const WT_NAME_RE = /^.+__wt-.+__[0-9]{8}(-[A-Za-z0-9]{4})?$/;

    // worktree add 命令 → 路径 token（跳过旗标及旗标值）；无路径返回 ""
    const worktreePathFromAdd = (t) => {
      const toks = t.trim().split(/\s+/);
      const ai = toks.findIndex((x) => x === "add");
      if (ai === -1) return "";
      for (let i = ai + 1; i < toks.length; i++) {
        const x = toks[i];
        if (x.startsWith("-")) {
          if (VALUE_FLAGS.has(x)) i++;
          continue;
        }
        return x;
      }
      return "";
    };

    // 单片判定：命中返回报错文案，否则空串
    const checkFrag = (frag) => {
      const t = frag.trim();
      if (!/\bgit\s+(merge|pull|worktree\s+add|push)\b/.test(t)) return "";

      const flags = new Set(t.split(/\s+/).filter((x) => x.startsWith("-")));

      if (/\bgit\s+merge\b/.test(t)) {
        // 裸 git merge＝打 usage，无合并行为，放行
        if (!/\bgit\s+merge\s+\S/.test(t)) return "";
        if (!["--ff-only", "--squash", "--abort", "--quit", "--continue", "-h", "--help"].some((f) => flags.has(f))) {
          return `[git-guard] ${LINEAR}实际命令片段：${t}。${KILL}`;
        }
      }
      if (/\bgit\s+pull\b/.test(t)) {
        if (!["--ff-only", "--rebase", "-r", "-h", "--help"].some((f) => flags.has(f))) {
          return `[git-guard] ${LINEAR}实际命令片段：${t}。${KILL}`;
        }
      }
      if (/\bgit\s+worktree\s+add\b/.test(t)) {
        const path = worktreePathFromAdd(t);
        if (!path) return ""; // 无路径 token（异常形态）不拦，交 git 自身报错
        if (!path.startsWith("../")) {
          return `[git-guard] ${WT_RULE}实际路径：${path}（须以 ../ 相对形态）。${KILL}`;
        }
        const name = path.slice(3);
        if (name.includes("/")) {
          return `[git-guard] ${WT_RULE}实际路径：${path}（禁含斜杠）。${KILL}`;
        }
        if (!WT_NAME_RE.test(name)) {
          return `[git-guard] ${WT_RULE}实际命名：${name}。${KILL}`;
        }
      }
      if (/\bgit\s+push\b/.test(t)) {
        // 非主支不并主：显式 refspec 直推主干是旁路——并主在主干分支上以 --squash 整合后
        // 普通 push。src 为空（删远端主干）同拦；HEAD:master 亦拦（无法静态判定当前分支，
        // 教学改普通形态）。远端特性分支的删除/推送不受影响
        const toks = t.split(/\s+/);
        const pi = toks.findIndex((x) => x === "push");
        let toPrimary = false;
        for (let i = pi + 1; i < toks.length; i++) {
          const x = toks[i];
          if (x.startsWith("-")) continue;
          if (x.includes(":")) {
            const c = x.indexOf(":");
            const src = x.slice(0, c);
            const dst = x.slice(c + 1);
            if (/^(master|main)$/.test(dst) && !/^(master|main)$/.test(src)) toPrimary = true;
          }
        }
        if (toPrimary) {
          return `[git-guard] 非主支不并主（来源 AGENTS.md 开发完成自动评审行）：refspec 直推主干是旁路——并主在主干分支上以 --squash 整合后普通 push。实际命令片段：${t}。${KILL}`;
        }
      }
      return "";
    };

    // ③ commit message——全命令面检查（不走分片）：-m 值可含换行（多段消息），分片会在
    // 消息内换行处切碎引号致误拦（2026-12-09 实证）。仅校验 -m/--message 的引号或单词值；
    // -F 文件与无 -m（--amend 复用等）fail-open（升级条件：出现实际漏拦事故）
    const checkCommit = (cmd) => {
      if (!/\bgit\s+commit\b/.test(cmd)) return "";
      const om = /(?:^|\s)-\w*m(?:\s+|--)\s*(?:"([^"]*)"|'([^']*)'|(\S+))/.exec(cmd);
      const msg = om ? (om[1] ?? om[2] ?? om[3] ?? "") : "";
      if (!msg) return "";
      if (/^(Merge|Revert)\b/i.test(msg)) return "";
      if (/^(feat|fix|docs|test|refactor|style|perf|build|ci|chore|revert)(\([^)]*\))?!?:\s?\S/i.test(msg)) return "";
      return `[git-guard] commit message 须英文 Conventional Commits（type(scope)?: subject）：实际「${msg.slice(0, 80)}」。git 生成的 Merge/Revert 豁免。${KILL}`;
    };

    // ---- janitor：worktree 用毕清理（④）----
    // piped git：失败/非零退出 resolve null，由调用方决定跳过语义（review-loop 同款）
    const gitQuiet = (args) =>
      new Promise((resolveP) => {
        execFile("git", args, { maxBuffer: 16 * 1024 * 1024, timeout: 10_000, killSignal: "SIGKILL" }, (err, stdout) => {
          resolveP(err ? null : String(stdout ?? ""));
        });
      });

    const wtBySid = new Map(); // sid -> Map<absPath, {mainRoot, ts}>
    const sessionDirs = new Map(); // sid -> session directory（路径解析基）
    const nudgedAt = new Map(); // sid -> last nudge ts（催办冷却）
    const idleTimers = new Map(); // sid -> pending Timeout

    // porcelain 行 → 路径（review-loop 同款：rename 取目标、quotepath 去引号）
    const porcelainPath = (l) => {
      let path = l.slice(3);
      const arrow = path.lastIndexOf(" -> ");
      if (arrow !== -1) path = path.slice(arrow + 4);
      if (path.startsWith('"') && path.endsWith('"')) path = path.slice(1, -1);
      return path;
    };
    // 自噪声不构成「树未净」——review-loop 评审工件与经验台账是 worktree 内合法驻留
    const isNoisePath = (p) => {
      const n = String(p).replace(/\\/g, "/");
      return (
        n === ".review-loop" || n.startsWith(".review-loop/") ||
        n === ".agent-experiences" || n.startsWith(".agent-experiences/")
      );
    };

    const dirOf = async (sid) => {
      let dir = sessionDirs.get(sid);
      if (dir === undefined) {
        const s = await ctx.session.get({ sessionID: sid });
        dir = s?.location?.directory || s?.directory || "";
        sessionDirs.set(sid, dir);
        capFifo(sessionDirs, 1024);
      }
      return dir || "";
    };

    const registerWorktree = async (sid, cmd) => {
      try {
        const path = worktreePathFromAdd(cmd);
        if (!path || !path.startsWith("../") || path.slice(3).includes("/") || !WT_NAME_RE.test(path.slice(3))) return;
        const dir = await dirOf(sid);
        if (!dir) return;
        const root = await gitQuiet(["-C", dir, "rev-parse", "--show-toplevel"]);
        if (root === null) return; // 会话目录非仓：无从谈起主仓
        const mainRoot = root.trim();
        const absp = resolve(dir, path);
        // before 面：此刻 worktree 尚未创建，不查存在性——pendingCreation 交巡检宽限
        if (!wtBySid.has(sid)) wtBySid.set(sid, new Map());
        capFifo(wtBySid);
        wtBySid.get(sid).set(absp, { mainRoot, ts: Date.now(), pending: true });
        logF(`[${new Date().toISOString()}] janitor registered (v2.3) ${absp} sid=${sid}`); // 低频事件，无条件留痕（可观测性）
      } catch (e) {
        logF(`[${new Date().toISOString()}] janitor register error sid=${sid}: ${e?.message}`);
      }
    };

    // git add 冲突标记咽喉闸：add 是入库咽喉，化石标记（<{7}/>{7} 起行）在此拦，孤立
    // ======= 是 setext/RST 分隔线放行；判例 INDEX 20261113-122423-d596 / 20261109-200732-8d41
    const CONFLICT_LINE = /^<{7}( |$)|^>{7}( |$)/;
    const denyAdd = (p, hits) => `[git-guard] git add 拦截：${p} 第 ${hits.slice(0, 5).join(",")}${hits.length > 5 ? " +" + (hits.length - 5) : ""} 行含化石冲突标记（<<<<<<< / >>>>>>>）。解法：两侧条目取并集后清除全部标记行再入库（判例 INDEX 20261113-122423-d596 / 20261109-200732-8d41）。${KILL}`;
    const markerHits = (abs) => {
      try {
        if (statSync(abs).size > 8_388_608) return []; // shortcut: >8MB 不整读防宿主 OOM，升级条件：大文件带标记漏拦事故
        return readFileSync(abs, "utf8").split(/\r?\n/).flatMap((l, i) => (CONFLICT_LINE.test(l) ? [i + 1] : []));
      } catch (e) {
        if (e?.code === "ENOENT") dbg(`anchor-miss ${abs}`); // 目录锚落空可观测（ag-276e7d），不再静默
        return []; // 已删/目录读不到：跳过不误拦
      }
    };
    const scanStatus = async (dir) => {
      const st = await gitQuiet(["-C", dir, "-c", "core.quotepath=false", "status", "--porcelain", "-uall"]);
      if (st === null) return "";
      for (const l of st.split("\n")) {
        const p = porcelainPath(l);
        if (l.trim() === "" || isNoisePath(p)) continue;
        const hits = markerHits(resolve(dir, p));
        if (hits.length) return denyAdd(p, hits);
      }
      return "";
    };
    // cd 片段 → 静态目标字面量（add 目录态扫描用）：~ 展开 HOME；裸 cd=HOME；变量/
    // 命令替换/cd - 非静态 → null（保持原锚，dbg anchor-fallback）。子壳内 cd 天然不落
    // 语句位，残盲区靠 markerHits 的 anchor-miss 可观测（ag-276e7d）
    const HOME_DIR = process.env.HOME || "";
    const cdTargetOf = (t) => {
      let arg = t.replace(/^cd\s+/, "").trim() || "~";
      arg = /^(".*"|'.*')$/.test(arg) ? arg.slice(1, -1) : arg; // 对称引号脱引号（同 checkAdd）
      if (arg === "-" || /[$`]/.test(arg)) {
        dbg(`anchor-fallback cd 非静态字面量: ${t.slice(0, 80)}`);
        return null;
      }
      if (arg === "~") arg = HOME_DIR;
      else if (arg.startsWith("~/")) arg = HOME_DIR + arg.slice(1);
      if (!arg) {
        dbg(`anchor-fallback cd 展开为空（HOME 未设？）: ${t.slice(0, 80)}`);
        return null;
      }
      return arg;
    };
    const checkAdd = async (frag, sid, cwd = "") => {
      // 目录锚：①本 add 片段前最后一个静态 cd 目标（绝对即用，相对对会话目录解析）
      // ②session location——命令内 cd 跨仓后真实 cwd≠会话目录，单靠②会放行
      //（ag-276e7d 真机探针）；双缺 skip 照旧。
      let dir = "";
      if (cwd.startsWith("/")) dir = cwd;
      else {
        const s = sid ? await ctx.session.get({ sessionID: sid }) : null; // fresh 取目录：session.move 后共享缓存（janitor 用，陈旧良性）会致错误 BLOCK
        const sess = s?.location?.directory || s?.directory || "";
        dir = cwd && sess ? resolve(sess, cwd) : sess;
      }
      if (!dir) return "";
      const toks = frag.trim().split(/\s+/);
      const explicit = []; let afterDD = false;
      const ai = toks.indexOf("add"); if (ai === -1) return ""; // 无 add 位置 token：词序列误中（如 grep "git add"）非真 add
      for (let i = ai + 1; i < toks.length; i++) {
        const x = toks[i];
        if (!afterDD && x === "--") { afterDD = true; continue; }
        if (!afterDD && x.startsWith("-")) continue;
        const p = /^(".*"|'.*')$/.test(x) ? x.slice(1, -1) : x; // LLM 文本≠shell 分词：对称引号脱引号
        if (p === "." || p === "./" || /[$*?[{~`]/.test(p)) return scanStatus(dir); // glob/brace/变量/命令替换/tilde 非静态 → 全扫描
        explicit.push(p);
      }
      if (!explicit.length) return scanStatus(dir);
      for (const p of explicit) {
        const hits = markerHits(resolve(dir, p));
        if (hits.length) return denyAdd(p, hits);
      }
      return "";
    };

    const evaluateClean = async (id) => {
      try {
        const wts = wtBySid.get(id);
        if (!wts || !wts.size) return;
        const nudges = [];
        for (const [absp, meta] of [...wts.entries()]) {
          if (!existsSync(absp)) {
            // pendingCreation 宽限 10min：before 面注册时目录尚不存在，创建在途/失败都别急着出册
            if (meta.pending && Date.now() - meta.ts < 600_000) continue;
            wts.delete(absp); // 他处已清或创建失败超宽限：出册
            dbg(`janitor gone ${absp}`);
            continue;
          }
          meta.pending = false;
          const brOut = await gitQuiet(["-C", absp, "rev-parse", "--abbrev-ref", "HEAD"]);
          const branch = brOut === null ? "" : brOut.trim();
          if (!branch || branch === "HEAD") {
            nudges.push({ absp, why: "游离 HEAD，无法安全判定分支归宿" });
            continue;
          }
          const st = await gitQuiet(["-C", absp, "status", "--porcelain"]);
          if (st === null) continue; // TOCTOU：仓失联，下轮再看
          const realDirty = st.split("\n").filter((l) => l.trim() !== "").map(porcelainPath).filter((p) => !isNoisePath(p));
          if (realDirty.length) {
            nudges.push({ absp, why: `树未净（未提交：${realDirty.slice(0, 3).join(",")}${realDirty.length > 3 ? ` +${realDirty.length - 3}` : ""}）` });
            continue;
          }
          // 树一致判定：主干 HEAD 树 == 分支树 → 分支零独有内容，-D 零丢失
          //（对 squash 整合鲁棒：不看祖先链，看树）；基线=main 仓 HEAD（缺口见 header）
          const tip = await gitQuiet(["-C", meta.mainRoot, "rev-parse", "HEAD"]);
          if (tip === null) continue;
          const same = await gitQuiet(["-C", meta.mainRoot, "diff", "--quiet", tip.trim(), branch]);
          if (same === null) {
            nudges.push({ absp, why: "分支树与主干 HEAD 有差异（内容未全部进入主干）" });
            continue;
          }
          const rm = await gitQuiet(["-C", meta.mainRoot, "worktree", "remove", "--force", absp]);
          const bd = rm === null ? null : await gitQuiet(["-C", meta.mainRoot, "branch", "-D", branch]);
          if (rm !== null && bd !== null) {
            wts.delete(absp);
            dbg(`janitor removed ${absp} (branch ${branch})`);
          } else {
            nudges.push({ absp, why: "自动清理命令失败（残留 lock/路径失联？）" });
          }
        }
        if (!wts.size) wtBySid.delete(id);
        if (nudges.length && Date.now() - (nudgedAt.get(id) || 0) >= NUDGE_COOLDOWN_MS) {
          nudgedAt.set(id, Date.now());
          capFifo(nudgedAt);
          for (const n of nudges) dbg(`janitor nudge ${n.absp}: ${n.why}`);
          const lines = nudges.map((n) => `- ${n.absp} — ${n.why}`).join("\n");
          await ctx.session.prompt({
            sessionID: id,
            text:
              `[git-guard janitor] worktree 用毕未清（铁律：review-loop 覆盖者审查绿后级联清理，任务内不 remove）：\n` +
              `${lines}\n` +
              `处理：确认审查绿后执行 git worktree remove --force <path> && git branch -D <branch>；` +
              `树净且分支树与主干一致时 janitor 下轮空闲自动清。豁免 GIT_GUARD_OFF=1。`,
          });
          dbg(`janitor nudged sid=${id} (${nudges.length})`);
        }
      } catch (e) {
        logF(`[${new Date().toISOString()}] janitor eval error sid=${id}: ${e?.message}`);
      }
    };

    // 命令面反射：execute.before 分片（merge/pull/worktree add）＋全命令（commit）＋
    // janitor 注册（门检通过才入册——被拦的 add 不进清理视野）
    ctx.tool.hook("execute.before", async (event) => {
      let block = "";
      let cmd = "";
      try {
        const tool = String(event?.tool || "").toLowerCase();
        // 原生工具面（v2.5）：Code Mode execute 内联调用 worktree_create 不经 bash 命令面
        //（2026-12-16 漏拦事故）——代码文本启发式拦截＋教学。fail-open 同既有口径：
        // 变量间接/动态构造绕过不设防，升级条件：实际二次事故
        if (tool === "execute" && /worktree_create/.test(String(event?.input?.code ?? ""))) {
            block = WT_NATIVE;
            if (debug) logF(`[${new Date().toISOString()}] BLOCK native worktree_create`);
        }
        if (tool !== "bash" && tool !== "shell") return;
        cmd = event?.input && typeof event.input === "object" ? String(event.input.command || "") : "";
        if (!cmd) return;
        // 按换行与 ;|& 切片逐片判定；|| 优先于 |（正则交替序保证）
        for (const frag of cmd.split(/\r?\n|&&|\|\||;|\||&/)) {
          const hit = checkFrag(frag);
          if (hit) {
            if (debug) logF(`[${new Date().toISOString()}] BLOCK ${String(frag).trim().slice(0, 80)}`);
            block = hit;
            break;
          }
        }
        if (!block) block = checkCommit(cmd);
        // git add 咽喉闸：逐含-add 分片检查（await 钩子内，同 janitor 注册纪律）。
        // 目录态线性扫描：cd 片段更新目录态、add 片段消费当前态（即本片段前最后一个
        // cd）；锚解析在 checkAdd；无 sessionID 时静态 cd 锚仍生效（ag-276e7d）
        if (!block && /\bgit\s+add\b/.test(cmd)) {
          if (!event?.sessionID) logF(`[${new Date().toISOString()}] add-gate: bash before 无 sessionID，仅 cd 锚生效（可观测性，同 saw-add 缝）`);
          let cwd = ""; // ""=未见静态 cd → checkAdd 回退 session location
          for (const frag of cmd.split(/\r?\n|&&|\|\||;|\||&/)) {
            const t = frag.trim();
            if (!t) continue;
            if (/^cd(\s|$)/.test(t)) {
              const d = cdTargetOf(t);
              if (d !== null) cwd = d.startsWith("/") || !cwd ? d : resolve(cwd, d);
              continue;
            }
            if (!/\bgit\s+add\b/.test(t)) continue;
            block = await checkAdd(t, event.sessionID, cwd);
            if (block) break;
          }
        }
        // 可观测性：worktree add 命令的 hook 触发与 sessionID 在场性（bash before 事件
        // 是否携带 sessionID 未实证——req-gate 实证仅覆盖 write 面，2026-12-09）
        if (/\bgit\s+worktree\s+add\b/.test(cmd)) {
          logF(`[${new Date().toISOString()}] janitor saw-add sid=${event?.sessionID ?? "MISSING"} cmd=${cmd.slice(0, 60)}`);
        }
        // janitor 注册 await 进钩子内——钩子上下文丢弃悬空 promise（2026-12-09 实证：
        // void registerWorktree 在 before/after 两面都静默失效，req-gate 的 await 模式正常）
        if (!block && /\bgit\s+worktree\s+add\b/.test(cmd) && event?.sessionID) {
          try {
            await registerWorktree(event.sessionID, cmd);
          } catch (e) {
            logF(`[${new Date().toISOString()}] janitor register error sid=${event?.sessionID}: ${e?.message}`);
          }
        }
      } catch (e) {
        // evaluation errors must never mis-block a tool call
        logF(`[${new Date().toISOString()}] error evaluation failed, fail-open: ${e?.message}`);
        return;
      }
      if (block) throw new Error(block);
    });

    // 空闲门（settle-auto 同款）：回合完成不立即巡检，空闲 ≥IDLE_MIN_MS 才跑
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
              evaluateClean(id).catch((e) => logF(`[${new Date().toISOString()}] eval crashed sid=${id}: ${e?.message}`));
            }, IDLE_MIN_MS);
            if (t && typeof t.unref === "function") t.unref();
            idleTimers.set(id, t);
          }
          if (controller.signal.aborted) return;
          logF(`[${new Date().toISOString()}] event loop ended; resubscribing in ${backoffMs}ms`);
        } catch (e) {
          if (controller.signal.aborted) return;
          logF(`[${new Date().toISOString()}] event loop crashed: ${e?.message}; resubscribing in ${backoffMs}ms`);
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
