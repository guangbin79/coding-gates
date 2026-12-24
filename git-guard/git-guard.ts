// git-guard.ts — OpenCode V2 plugin: enforce Git reflexes on bash/shell commands
// ①线性历史：git merge 须 --ff-only 或 --squash（2026-12-09 用户裁定：多 agent 并行
//   开发以 squash 整合；--abort/--quit/--continue 裸 merge 不受限），git pull 须
//   --rebase/-r 或 --ff-only ②worktree add 形态：../<REPO>__wt-<TYPE>-<BRIEF>__<MMDDHHMM>
//   [-4位随机]，同级父目录、禁斜杠；v2.7（2026-12-24 路线 A 裁定）原生 worktree_create
//   工具腿语义翻转：拦工具→校验 name 公式（wtNameOk 单一真源＝禁斜杠＋禁空白＋WT_NAME_RE，
//   腿②/janitor/工具面三处零漂移）——字面合规放行＋janitor 入册（落位＝主仓父目录，对齐
//   全局 worktree.directory=".."）；不合规/缺 name 拦＋教公式；变量间接拦＋教公式＋shell
//   双出路（缺 name 放行＝放走确定违规，有意偏离家规 fail-open）。挂账：config 未部署期
//   工具面落位盲区——放行时 logF 留痕，升级条件＝发现落位漂移实例）
//   ③commit message：英文 Conventional Commits——
//   全命令面检查（-m 值可跨行，分片会切碎引号误拦，2026-12-09 实证）④worktree janitor：
//   execute.before 观测本会话 worktree add（after 对 bash 面未实证触发——2026-12-09 实弹
//   janitor 静默失效根因；before 已被 merge 探针实证），空闲巡检——树净（除自噪声）∧ 分支
//   树与主干 HEAD 树一致（git diff --quiet，对 squash 鲁棒）→ 自动 remove --force +
//   branch -D（树一致才 -D，零内容丢失）；否则 nudge 催办（30min 冷却）。注册时
//   worktree 尚未创建 → pendingCreation 10min 宽限。
//   ⑤主仓直改兜底闸（v2.6，2026-12-23）：edit/write/batch_edit＋git commit 面按机械谓词拦
//   主仓直改——worktree 零容忍（AGENTS.md 2026-12-23 行）的第二反射腿，与 agora 直改闸互备。
//   谓词：被触及仓未提交变更集＝tracked numstat＋untracked porcelain 整集（既有脏账保守计入），
//   ≤1 文件且 ≤20 行＝Trivial 放行；commit 面只看 staged（空 staged＝Trivial——case f 兼容前提）。
//   worktree env 钉死判定：git-dir 含 /.git/worktrees/ 或 git-dir≠git-common-dir 恒放行；
//   unborn HEAD 退化为全按 porcelain 计不抛错。已知盲区（挂账）：Code Mode execute 内联工具
//   调用是否触发 execute.before 未实证——按家规 fail-open 不设防，事故驱动升级。
//   ⑥wt-new 入册腿（v2.8，2026-12-24）：execute.after 解析 bash/shell 结果输出中的
//   WT-REGISTER:<worktree绝对路径> 单行标记（wt-new 成功 stdout 约定）→ 防伪后复用 janitor
//   registerWt 入册（tag=wt-new；代清/催办全覆盖）。头部④「after 未实证」挂账由 saw 留痕对账。
//   ⑦strategy registry sweep（v2.9，2026-12-24）：gy-worktree-strategy 插件经 jsonl 入册
//   （strategy 树走 server 内部 git 不经 bash——execute 面全盲，jsonl 唯一通道，F6 裁决）；
//   空闲巡检追加读 wt-family-registry.jsonl 折叠 tombstone 代清（⑤谓词复用＋防伪＋10min 龄
//   宽限防「刚创建未动工即被他会在册秒清」），容忍撕裂尾行。同票：worktree_create 工具腿
//   accept 集扩「公式名 ∪ TYPE-BRIEF 编码」（编码名由 strategy 代铸公式树＋jsonl 入册，
//   工具腿不再重复登记内存册；bash 面 WT_NAME_RE 一字不动）。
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
// - ⑤闸挂账（终闸 B/C 册 2026-12-23）：bash 面非 commit 文件写入（echo/cat >）旁路本闸；
//   edit 触及路径 symlink 借道 worktree、噪声段 `..` 穿越、--git-dir 形态锚不识别——未设防
// - add 闸 fail-open 面：commit -a 隐式暂存、目录级 add、子壳/空格引号/pathspec 魔法——
//   升级条件：实际漏拦事故。仓子目录 cwd 漂移已收敛（v2.4 cd 前缀静态锚，ag-276e7d）；
//   子壳内 cd/变量 cd 仍盲，经 anchor-miss/anchor-fallback dbg 可观测。
//
// Kill switch: GIT_GUARD_OFF=1 → setup 注册零 hook（插件惰性）。
// GIT_GUARD_WT_GATE_OFF=1 → ⑤ 主仓直改兜底闸零拦截（独立开关服务级生效，其余腿不受影响）。
// GIT_GUARD_DEBUG=1 → 评估行落 <TMPDIR||/tmp>/opencode/git-guard/guard-debug.log。
// GIT_GUARD_IDLE_MIN_S（默认 10）、GIT_GUARD_NUDGE_COOLDOWN_S（默认 1800）为 e2e 缝。

import { execFile } from "node:child_process"
import { appendFileSync, existsSync, mkdirSync, readFileSync, statSync } from "node:fs"
import { basename, dirname, resolve } from "node:path"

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
    // 工具面拒因（v2.7 翻转后拦截即教学）：字面违规/缺 name→教公式；变量间接→教公式＋shell 双出路
    const WT_FORMULA = `name 铁律公式：<REPO>__wt-<TYPE>-<BRIEF>__<MMDDHHMM>[-4位随机]（例 coding-gates__wt-fix-bug__12240935-ab12），或 TYPE-BRIEF 编码（例 fix-login，strategy 插件代铸全公式落位），禁斜杠禁空白。`;
    const WT_CREATE_DENY = (detail, dual) =>
      `[git-guard] worktree_create ${detail}。${WT_FORMULA}` +
      (dual ? `双出路：①改字面 name 直调本工具；②改走 shell 面 git worktree add ../<合规name> -b wt/<branch>（命令面守卫可见、janitor 可代管）。` : ``) +
      `${KILL}`;

    // -b/-B/--prefix 后跟一个值参数，取路径时须连值一起跳过
    const VALUE_FLAGS = new Set(["-b", "-B", "--prefix"]);
    const WT_NAME_RE = /^.+__wt-.+__[0-9]{8}(-[A-Za-z0-9]{4})?$/;
    // name 级合规单一真源（v2.7，2026-12-24）：禁斜杠＋禁空白＋WT_NAME_RE——腿② shell add、
    // worktree_create 工具面、janitor 注册三处同调零漂移；../ 前缀检查留在腿②不进本谓词
    const wtNameOk = (name) => !name.includes("/") && !/\s/.test(name) && WT_NAME_RE.test(name);
    // 编码名谓词（v2.9 T1 工具腿扩展，2026-12-24）：TYPE-BRIEF 单 dash 编码——与
    // gy-worktree-strategy.ts encodingOf 同语义（无空白无斜杠无 ..、首 dash 非空段、≤200、
    // 禁 __wt- 前缀——公式残缺形态留给 wtNameOk 分支拒因教学，终闸 C 册 s1）；
    // 命中即放行（strategy 代铸公式树并 jsonl 入册，工具腿不再登记内存册）；漂移由
    // tests/wt-name-cases.tsv 共享夹具钉住（F7）
    const encodingOk = (name) =>
      !/\s/.test(name) && !name.includes("/") && !name.includes("..") && !name.includes("__wt-") && name.length <= 200 &&
      name.includes("-") && name.indexOf("-") > 0 && name.indexOf("-") < name.length - 1;
    // strategy 在场探针（终闸 A 册 W1）：编码名放行依赖 gy-worktree-strategy 代铸——部署面
    // 缺席（未装/未重启）时放行会让 core 按原名落非公式树且两册全盲（游离清理体系），照旧拦＋教公式。
    // 探针＝部署面文件存在性；文件在场但插件加载失败的 restart 窗口与 F6 落位盲区同级挂账
    const STRATEGY_TS = process.env.WT_STRATEGY_TS || `${process.env.HOME}/.config/opencode/plugins/gy-worktree-strategy.ts`;
    const strategyPresent = () => existsSync(STRATEGY_TS);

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

    // worktree_create 工具面 name 实参提取（v2.7 文本启发式，字面量 fail-close 沿用）：
    // 逐调用点 → {kind:"lit",name} 字面量｜{kind:"ind"} 变量间接/拼接/模板插值｜{kind:"none"}
    // 缺 name（无实参＝工具生成名必非公式，确定违规）；纯提及（无调用点）同按 none 拦（fail-close）
    const wtCreateNamesOf = (code) => {
      const text = String(code ?? "");
      const out = [];
      const re = /worktree_create\s*\(/g;
      for (let m; (m = re.exec(text)); ) {
        const nxt = text.indexOf("worktree_create", re.lastIndex);
        // 窗口两向均封顶 240：后文再有提及时不无限延伸，防无关 name 字面量误归本调用点
        const seg = text.slice(re.lastIndex, Math.min(nxt === -1 ? text.length : nxt, re.lastIndex + 240));
        const lit = /\bname\s*:\s*(["'`])((?:(?!\1).)*)\1/.exec(seg);
        if (lit && !(lit[1] === "`" && lit[2].includes("${")) && !/^\s*\+/.test(seg.slice(lit.index + lit[0].length))) {
          out.push({ kind: "lit", name: lit[2] });
        } else if (/\bname\s*:/.test(seg) || /\bname\b\s*[,}]/.test(seg) || /\{\s*\.\./.test(seg)) {
          out.push({ kind: "ind" }); // 简写 {name}／展开 {...opts}＝变量间接非缺 name；\b 防 dirname/filename 等尾缀误吞
        } else {
          out.push({ kind: "none" });
        }
      }
      // 纯提及/别名/括号访问（零调用点）才按缺 name 拦（fail-close 沿用 v2.5）；
      // 提及与调用点并存时以调用点判定，合规调用不因旁文提及误拦
      if (!out.length && text.includes("worktree_create")) out.push({ kind: "none" });
      return out;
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
        if (!wtNameOk(name)) {
          return `[git-guard] ${WT_RULE}实际命名：${name}（禁斜杠禁空白＋__wt-...__<8位>[-4位随机]）。${KILL}`;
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

    const registerWt = (sid, mainRoot, absp, tag = "v2.3") => {
      if (!wtBySid.has(sid)) wtBySid.set(sid, new Map());
      capFifo(wtBySid);
      wtBySid.get(sid).set(absp, { mainRoot, ts: Date.now(), pending: true });
      logF(`[${new Date().toISOString()}] janitor registered (${tag}) ${absp} sid=${sid}`); // 低频事件，无条件留痕（可观测性；tag 区分注册面，F6 排查用）
    };
    const registerWorktree = async (sid, cmd) => {
      try {
        const path = worktreePathFromAdd(cmd);
        if (!path || !path.startsWith("../") || !wtNameOk(path.slice(3))) return;
        const dir = await dirOf(sid);
        if (!dir) return;
        const root = await gitQuiet(["-C", dir, "rev-parse", "--show-toplevel"]);
        if (root === null) return; // 会话目录非仓：无从谈起主仓
        // before 面：此刻 worktree 尚未创建，不查存在性——pendingCreation 交巡检宽限
        registerWt(sid, root.trim(), resolve(dir, path));
      } catch (e) {
        logF(`[${new Date().toISOString()}] janitor register error sid=${sid}: ${e?.message}`);
      }
    };
    // 工具面注册（F1①，v2.7）：合规 name 入册——落位＝主仓父目录/name（对齐全局
    // worktree.directory=".."），branch 清理时现读（pending 宽限同 shell 面）
    const registerWtCreate = async (sid, names) => {
      const dir = await dirOf(sid);
      if (!dir) return;
      const root = await gitQuiet(["-C", dir, "rev-parse", "--show-toplevel"]);
      if (root === null) return; // 会话目录非仓：无从谈起主仓
      for (const name of names) registerWt(sid, root.trim(), resolve(dirname(root.trim()), name), "v2.7-tool");
    };
    // ⑥ wt-new 入册（v2.8）：解析结果输出中的 WT-REGISTER:<worktree绝对路径> 单行标记
    // → 防伪后复用 janitor registerWt 入册（tag=wt-new，与 bash 面同待遇：代清/催办全覆盖）。
    // 人类终端调用无钩子不入册——与一切人类操作同口径，人工清理（挂账）。输出多形状兼容
    const wtRegisterPathsOf = (res) => {
      const r = res && typeof res === "object" ? res : {};
      const texts = [];
      if (typeof r.output === "string") texts.push(r.output); // 形状①：output 串
      if (r.metadata && typeof r.metadata === "object" && typeof r.metadata.output === "string") texts.push(r.metadata.output); // 形状②
      if (Array.isArray(r.content)) for (const c of r.content) if (c?.type === "text" && typeof c.text === "string") texts.push(c.text); // 形状③ 文本块
      const out = [];
      for (const t of texts) {
        const re = /^WT-REGISTER:(.+)$/gm; // 行锚：父目录含空白也不截断
        for (let m; (m = re.exec(t)); ) out.push(m[1].trim());
      }
      return out;
    };
    const registerWtNew = async (sid, res) => {
      try {
        const paths = wtRegisterPathsOf(res);
        if (!paths.length) return; // 无标记零动作：session/git 查询都不发生（热路径零开销）
        const dir = await dirOf(sid);
        if (!dir) return;
        const root = await gitQuiet(["-C", dir, "rev-parse", "--show-toplevel"]);
        if (root === null) return; // 会话目录非仓：无从谈起主仓
        // 防伪（ocr r1 high）：输出非 authentic——伪标记可驱 janitor 强删他人 worktree；主仓父目录＋REPO 前缀＋公式名三重同源
        const parent = dirname(root.trim());
        const repo = basename(root.trim());
        for (const p of paths) {
          const base = (p.startsWith("/") ? resolve(p) : "").slice(parent.length + 1);
          if (!base.startsWith(repo + "__wt-") || !wtNameOk(base)) continue;
          registerWt(sid, root.trim(), parent + "/" + base, "wt-new");
        }
      } catch (e) {
        logF(`[${new Date().toISOString()}] janitor wt-new register error sid=${sid}: ${e?.message}`);
      }
    };

    // ⑦ strategy 树 jsonl 册读侧（v2.9）：gy-worktree-strategy create/remove 双向 append
    //（F6——strategy 走 server 内部 git 不经 bash，execute 面全盲）；本侧只读＋折叠＋代清。
    // 路径与写侧同源（WT_FAMILY_REGISTRY 测试缝，缺省 XDG 数据目录）；撕裂/坏行跳过
    //（O_APPEND 短行并发写可能交错）；防伪同 WT-REGISTER 腿（basename 过 wtNameOk＋主仓父目录同侧）
    const REG_PATH = process.env.WT_FAMILY_REGISTRY ||
      `${process.env.XDG_DATA_HOME || `${process.env.HOME}/.local/share`}/opencode/wt-family-registry.jsonl`;
    const regAppend = (row) => {
      try {
        mkdirSync(dirname(REG_PATH), { recursive: true });
        appendFileSync(REG_PATH, `${JSON.stringify(row)}\n`);
      } catch (e) {
        logF(`[${new Date().toISOString()}] registry append error: ${e?.message}`);
      }
    };
    const regLiveRows = () => {
      const out = new Map();
      try {
        for (const l of readFileSync(REG_PATH, "utf8").split("\n")) {
          if (!l.trim()) continue;
          let r;
          try { r = JSON.parse(l); } catch { continue; } // 撕裂尾行/坏行跳过（容忍契约）
          // 字段类型防伪（终闸 B6）：create 行 root/ts 类型不对即弃行——坏行 TypeError 瘫痪整轮 sweep／NaN 比较绕过龄宽限
          if (r && (r.op === "tombstone" || (r.op === "create" && typeof r.root === "string" && typeof r.ts === "number")) && typeof r.path === "string") out.set(r.path, r);
        }
      } catch (e) {
        if (e?.code !== "ENOENT") logF(`[${new Date().toISOString()}] registry read error: ${e?.message}`);
      }
      return out; // path → 末行记录（create＝在册；tombstone＝已清）
    };
    // 空闲巡检追加读册代清（⑤谓词复用）：10min 龄宽限防「刚创建未动工的新树（恒净且==主干）
    // 被他会话空闲秒清」；带外已清→册内补 tombstone；strategy 树无所属会话不可催办，
    // 不可清者 dbg 留痕
    let lastSweepMs = 0;
    const sweepRegistry = async () => {
      if (Date.now() - lastSweepMs < 300_000) return; // 全局册 5min 节流（ocr r2：每会话 idle 全量读册×每行 4 个 git 子进程风暴）
      lastSweepMs = Date.now();
      try {
        for (const [absp, r] of regLiveRows()) {
          if (r.op !== "create") continue;
          if (Date.now() - (r.ts || 0) < 600_000) continue;
          const base = basename(absp);
          if (!r.root || !wtNameOk(base) || resolve(dirname(absp)) !== resolve(dirname(r.root))) {
            dbg(`registry sweep skip 防伪不过 ${absp}`);
            continue;
          }
          if (!existsSync(absp)) {
            regAppend({ v: 1, op: "tombstone", path: absp, ts: Date.now() }); // 带外清除补记
            dbg(`registry sweep gone ${absp}`);
            continue;
          }
          const brOut = await gitQuiet(["-C", absp, "rev-parse", "--abbrev-ref", "HEAD"]);
          const branch = brOut === null ? "" : brOut.trim();
          if (!branch || branch === "HEAD") {
            dbg(`registry sweep keep ${absp}（游离 HEAD，无法安全判定分支归宿）`); // ⑤ 同谓词：detached 禁代清（终闸 B1：跳脏检后 diff 在主仓自比恒等→误删脏树，实弹数据销毁）
            continue;
          }
          const st = await gitQuiet(["-C", absp, "status", "--porcelain"]);
          const dirty = st === null ? ["eval-lost"] : String(st).split("\n").filter((l) => l.trim() !== "").map(porcelainPath).filter((p) => !isNoisePath(p));
          let same = null;
          if (!dirty.length && existsSync(r.root)) {
            const tip = await gitQuiet(["-C", r.root, "rev-parse", "HEAD"]);
            if (tip !== null) same = await gitQuiet(["-C", r.root, "diff", "--quiet", tip.trim(), branch]);
          }
          if (same === null) {
            dbg(`registry sweep keep ${absp}（${dirty.length ? `树未净/${branch || "游离 HEAD"}` : "主干基线失联"}）`);
            continue;
          }
          const rm = await gitQuiet(["-C", r.root, "worktree", "remove", "--force", absp]);
          const bd = rm === null ? null : await gitQuiet(["-C", r.root, "branch", "-D", branch]);
          if (rm !== null && bd !== null) {
            regAppend({ v: 1, op: "tombstone", path: absp, ts: Date.now() });
            dbg(`registry sweep removed ${absp} (branch ${branch})`);
          } else dbg(`registry sweep remove-failed ${absp}`);
        }
      } catch (e) {
        logF(`[${new Date().toISOString()}] registry sweep error: ${e?.message}`);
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

    // ---- ⑤ 主仓直改兜底闸：edit/write/batch_edit＋git commit 面（worktree 零容忍第二反射腿）----
    const WT_GATE_OFF = process.env.GIT_GUARD_WT_GATE_OFF === "1";
    const WTG_TRIVIAL = (d) => d.files <= 1 && d.lines <= 20;
    const WTG_DENY = (files, lines, staged) =>
      `[git-guard] 主仓直改兜底闸：worktree 零容忍——除 Trivial（≤1 文件且 ≤20 行）外，所有修改必须先按铁律建 worktree 再动手。` +
      `${staged ? "staged 变更集" : "本仓按全仓脏集判定"}：${files} 文件 / ${lines} 行${staged ? "" : "（含仓内既有脏账，保守有意计入 agent 判定）"}，超限即拦。` +
      `worktree 命名公式 ../\${REPO}__wt-\${TYPE}-\${BRIEF}__\${MMDDHHMM}[-4位随机]，签出在仓库同级父目录、路径禁斜杠；线性历史铁律：git merge 须 --ff-only/--squash、git pull 须 --rebase/-r 或 --ff-only。拦截即教学：先建 worktree，在 worktree 内完成改动再合入。` +
      `豁免：GIT_GUARD_WT_GATE_OFF=1 仅服务级生效（opencode serve 进程 env 设该值并重启服务；只关本腿，其余 git 闸仍在）。`;
    // worktree env：钉死主判＝git-dir 含 /.git/worktrees/；兜底＝git-dir≠git-common-dir
    //（bare/--separate-git-dir 布局 git-dir 不含字面 /.git/worktrees/，B 册 F3）
    const isWorktreeEnv = async (root) => {
      const gd = await gitQuiet(["-C", root, "rev-parse", "--git-dir"]);
      if (gd === null) return false;
      if (gd.includes("/.git/worktrees/")) return true;
      const cd = await gitQuiet(["-C", root, "rev-parse", "--git-common-dir"]);
      return cd !== null && resolve(root, cd.trim()) !== resolve(root, gd.trim()); // 归一后比较，防相对/绝对形态误判
    };
    // untracked 新文件行数（内容行口径与 numstat 同形——数换行符无尾换行差一行，B 册 F4；
    // >8MB 不整读按超限计，markerHits 同款短路）
    const untrackedLines = (abs) => {
      try {
        if (statSync(abs).size > 8_388_608) return 1_000_000;
        const txt = readFileSync(abs, "utf8");
        if (!txt) return 0;
        const n = txt.split(/\r?\n/).length;
        return txt.endsWith("\n") ? n - 1 : n;
      } catch {
        return 0; // 读不到（竞态/已删）：不计行，file 计数已含
      }
    };
    const numstatFold = (l) => {
      const seg = l.split("\t");
      if (!l.trim() || seg.length < 3) return null;
      return {
        path: porcelainPath(`?? ${seg[2]}`), // 复用 quotepath 脱引号归一（porcelain 同形前缀）
        add: seg[0] === "-" ? 0 : Number.parseInt(seg[0], 10) || 0,
        del: seg[1] === "-" ? 0 : Number.parseInt(seg[1], 10) || 0,
      };
    };
    // numstat 折叠求和（dirtySet/stagedSet 共用，防两处漂移）；git 失败 → null
    const numstatSum = async (root, ref) => {
      let files = 0, lines = 0;
      const num = await gitQuiet(["-C", root, "-c", "core.quotepath=false", "diff", "--numstat", ref]);
      if (num === null) return null;
      for (const l of num.split("\n")) {
        const e = numstatFold(l);
        if (!e || isNoisePath(e.path)) continue;
        files++; lines += e.add + e.del;
      }
      return { files, lines };
    };
    // 全仓脏集：tracked numstat（vs HEAD 含 staged）＋untracked porcelain 整集；unborn
    // HEAD 退化为全按 porcelain 计不抛错；status 失联 → null（调用方 fail-open）
    const dirtySet = async (root) => {
      let files = 0, lines = 0;
      const tracked = await numstatSum(root, "HEAD");
      if (tracked !== null) {
        files += tracked.files; lines += tracked.lines;
      }
      const st = await gitQuiet(["-C", root, "-c", "core.quotepath=false", "status", "--porcelain", "-uall"]);
      if (st === null) return null;
      const unborn = tracked === null;
      for (const l of st.split("\n")) {
        if (!l.trim()) continue;
        const p = porcelainPath(l);
        if (isNoisePath(p)) continue;
        if (unborn || l.startsWith("?? ")) { // 正常仓只补 "??"（tracked 已在 numstat）；unborn 全计
          files++;
          lines += untrackedLines(resolve(root, p));
        }
      }
      return { files, lines };
    };
    // 触及路径提取（req-gate 同形）：edit/write 顶层 filePath/file_path/path；batch_edit 逐 edits[].path
    const touchedPathsOf = (a, tool) =>
      tool === "batch_edit" && Array.isArray(a?.edits)
        ? a.edits.flatMap((e) => (e && typeof e === "object" && typeof e.path === "string" && e.path ? [e.path] : []))
        : ["filePath", "file_path", "path"].map((k) => a?.[k]).filter((v) => typeof v === "string" && v);
    // 触及面噪声判定：绝对/相对同判（isNoisePath 只认相对前缀——janitor 口径零改动）
    const isNoiseTouched = (p) => /(^|\/)\.(review-loop|agent-experiences)(\/|$)/.test(String(p).replace(/\\/g, "/"));
    const repoRootOf = async (dir, cache) => {
      if (cache.has(dir)) return cache.get(dir);
      const r = await gitQuiet(["-C", dir, "rev-parse", "--show-toplevel"]);
      const root = r === null ? "" : r.trim();
      cache.set(dir, root);
      return root;
    };
    const checkEditGate = async (event, tool) => {
      const a = event?.input && typeof event.input === "object" ? event.input : {};
      const touched = touchedPathsOf(a, tool).filter((p) => !isNoiseTouched(p));
      if (!touched.length) return ""; // 纯自噪声路径放行（janitor 同口径）
      const sess = await sessDirOf(event?.sessionID || "");
      const cache = new Map();
      const roots = new Set();
      for (const p of touched) {
        let abs = "";
        if (p.startsWith("/")) abs = p;
        else if (sess) abs = resolve(sess, p);
        if (!abs) continue; // 相对路径且会话目录缺席：锚不存，fail-open
        const root = await repoRootOf(dirname(abs), cache);
        if (root) roots.add(root);
      }
      for (const root of roots) { // batch_edit 多仓逐判，任一仓超限即拦
        if (await isWorktreeEnv(root)) continue; // worktree env 恒放行
        const d = await dirtySet(root);
        if (d === null) continue; // 评估异常 fail-open
        if (WTG_TRIVIAL(d)) continue;
        return WTG_DENY(d.files, d.lines, false);
      }
      return "";
    };
    // cd 静态锚扫描（⑤ commit 面消费；既有 add 闸锚链同形但任务边界禁改——漂移风险挂账）
    const cdAnchorOf = (cmd) => {
      let cwd = "";
      for (const frag of cmd.split(/\r?\n|&&|\|\||;|\||&/)) {
        const t = frag.trim();
        if (!t || !/^cd(\s|$)/.test(t)) continue;
        const d = cdTargetOf(t);
        if (d !== null) cwd = d.startsWith("/") || !cwd ? d : resolve(cwd, d);
      }
      return cwd;
    };
    // commit 面：锚优先级＝-C 目标 > cd 静态锚 > 会话目录；one-shot 退按全仓脏集；空 staged＝Trivial
    const checkCommitFace = async (cmd, sid, oneShot) => {
      const cwd = cdAnchorOf(cmd);
      const gc = gitCOf(cmd);
      const sess = await sessDirOf(sid);
      let dir = "";
      if (gc) {
        const g = gc === "~" ? HOME_DIR : gc.startsWith("~/") ? HOME_DIR + gc.slice(1) : gc;
        if (g.startsWith("/")) dir = g;
        else {
          const b = cwd.startsWith("/") ? cwd : sess;
          if (b) dir = resolve(b, g);
        }
      } else if (cwd.startsWith("/")) dir = cwd;
      else dir = cwd && sess ? resolve(sess, cwd) : sess;
      if (!dir) return "";
      const root = await repoRootOf(dir, new Map());
      if (!root || (await isWorktreeEnv(root))) return ""; // 非仓不管；worktree env 恒放行
      // merge --squash 在途（写 SQUASH_MSG）／冲突合并续提交（MERGE_MSG）：staged＝
      // sanctioned 整合集（worktree 并主家规流），放行——拆两步提交是自然写法（B 册 F1）
      const gd = await gitQuiet(["-C", root, "rev-parse", "--git-dir"]);
      if (gd !== null && (existsSync(resolve(root, gd.trim(), "SQUASH_MSG")) || existsSync(resolve(root, gd.trim(), "MERGE_MSG")))) return "";
      const d = oneShot ? await dirtySet(root) : await numstatSum(root, "--cached"); // --cached 对 unborn HEAD 即对空树（实测可用）
      if (d === null) return ""; // 评估异常 fail-open
      if (WTG_TRIVIAL(d)) return "";
      return WTG_DENY(d.files, d.lines, !oneShot);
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
    // commit 命令扫描（终闸 A/C 册 F1/F2）：commit 后①非旗标位置 token＝pathspec 直提
    // ②--all／-a 系旗标（-am/-uia）③--include[=]——皆「执行时才暂存」的 one-shot 形态
    //（before 快照 staged 必空）。值参吞值：对称引号值跨 token 吞至闭引号（-m 多词消息
    // 不得误判——case f 兼容前提），全命令 token 走（同 checkCommit 口径）
    const COMMIT_VALUE_FLAGS = new Set(["-m", "--message", "-F", "--file", "-C", "-c", "--reedit-message", "--author", "--date", "--fixup", "--squash"]);
    const commitScan = (cmd) => {
      const toks = String(cmd).trim().split(/\s+/);
      const ci = toks.indexOf("commit");
      if (ci === -1) return null;
      const out = { pathspec: false, oneShotFlag: false };
      let quote = "", expectVal = false;
      for (let i = ci + 1; i < toks.length; i++) {
        const x = toks[i];
        if (quote) { // 引号值未闭：吞至闭引号 token
          if (x.endsWith(quote)) quote = "";
          continue;
        }
        if (expectVal) {
          expectVal = false;
          if (/^["']/.test(x) && !x.endsWith(x[0])) quote = x[0];
          continue;
        }
        if (x.startsWith("-")) {
          if (x === "--all" || /^-[a-z]*a[a-z]*$/i.test(x) || x === "--include" || x.startsWith("--include=")) out.oneShotFlag = true;
          if (COMMIT_VALUE_FLAGS.has(x) || /^-[a-z]*[mCFcS]$/i.test(x) || x === "--include") expectVal = true; // -am/-cm 组合旗标尾值参同吞
          continue;
        }
        out.pathspec = true;
      }
      return out;
    };

    // git 子命令判定（容 -C/--git-dir 全局旗标形态——\bgit\s+commit\b 在彼失配，C 册 F1）
    const GIT_GLOBAL_VALUE_FLAGS = new Set(["-C", "--git-dir", "--work-tree", "--namespace"]);
    const isCommitCmd = (t) => {
      const toks = String(t).trim().split(/\s+/);
      const gi = toks.indexOf("git");
      if (gi === -1) return false;
      let expectVal = false;
      for (let i = gi + 1; i < toks.length; i++) {
        const x = toks[i];
        if (expectVal) { expectVal = false; continue; }
        if (x.startsWith("-")) {
          if (GIT_GLOBAL_VALUE_FLAGS.has(x)) expectVal = true;
          continue;
        }
        return x === "commit";
      }
      return false;
    };
    // git -C 目标提取（C 册 F1）：commit 片段 -C 优先于 cd 锚与会话目录（cdAnchorOf 只认 cd）
    const gitCOf = (cmd) => {
      for (const frag of cmd.split(/\r?\n|&&|\|\||;|\||&/)) {
        const t = frag.trim();
        if (!/\bgit\s+-C\s+\S/.test(t) || !isCommitCmd(t)) continue;
        const m = /\bgit\s+-C\s+("([^"]*)"|'([^']*)'|(\S+))/.exec(t);
        const v = m ? (m[2] ?? m[3] ?? m[4] ?? "") : "";
        return v;
      }
      return "";
    };
    const sessDirOf = async (sid) => {
      const s = sid ? await ctx.session.get({ sessionID: sid }) : null;
      return s?.location?.directory || s?.directory || "";
    };

    ctx.tool.hook("execute.before", async (event) => {
      // ---- ⑤ edit/write/batch_edit 面：主仓直改兜底闸——独立段 fail-open，bash 面零触碰
      const tool0 = String(event?.tool || "").toLowerCase();
      if (!WT_GATE_OFF && (tool0 === "edit" || tool0 === "write" || tool0 === "batch_edit")) {
        let eblock = "";
        try {
          eblock = await checkEditGate(event, tool0);
        } catch (e) {
          logF(`[${new Date().toISOString()}] wt-gate edit-face evaluation failed, fail-open: ${e?.message}`);
        }
        if (eblock) {
          if (debug) logF(`[${new Date().toISOString()}] BLOCK ${tool0}-face`);
          throw new Error(eblock); // throw 即拦（try 外，同 req-gate/bash 面形态）
        }
        return; // edit 面已处置，不落 bash 命令反射
      }
      // ---- worktree_create 工具腿（v2.7 语义翻转，2026-12-24 路线 A）：拦工具→校验 name——
      // 字面合规放行＋janitor 入册；不合规/缺 name 拦＋教公式；变量间接拦＋教公式＋shell 双出路。
      // 独立段 throw（主 try 的 fail-open catch 会吞 throw——v2.5 版 block 正是被 tool!==
      // bash 早退吞成 no-op，ag-6b2b90ff 实证）；其余 execute 调用零触碰
      if (tool0 === "execute" && String(event?.input?.code ?? "").includes("worktree_create")) {
        let names = [];
        const encNames = []; // 编码名 accept 集（v2.9）：留痕＋不登记内存册，jsonl 由 strategy 侧另录
        let wblock = "";
        try {
          for (const c of wtCreateNamesOf(String(event.input.code))) {
            if (c.kind === "lit" && (wtNameOk(c.name) || (strategyPresent() && encodingOk(c.name)))) {
              if (wtNameOk(c.name)) names.push(c.name); // 全公式：内存册照旧；编码名走 encNames（jsonl 由 strategy 侧另录，防双册幻影）
              else encNames.push(c.name);
              continue;
            }
            if (c.kind === "ind") dbg(`anchor-fallback wt-create name 间接，无法静态取字面: ${String(event.input.code).slice(0, 80)}`);
            if (c.kind === "ind") wblock = WT_CREATE_DENY("name 为变量间接，无法静态校验", true);
            else if (c.kind === "lit") wblock = WT_CREATE_DENY(`name「${c.name}」不合公式`, false);
            else wblock = WT_CREATE_DENY("缺 name 实参——工具生成名必非公式（确定违规）", false);
            break;
          }
        } catch (e) {
          logF(`[${new Date().toISOString()}] wt-create face evaluation failed, fail-open: ${e?.message}`);
        }
        if (wblock) {
          if (debug) logF(`[${new Date().toISOString()}] BLOCK execute-face worktree_create`); // 拦截留痕同各面（F6 排查口径）
          throw new Error(wblock);
        }
        if (encNames.length)
          logF(`[${new Date().toISOString()}] native worktree_create encoding accepted names=${encNames.join(",")} (strategy-owned, jsonl 入册) sid=${event?.sessionID ?? "MISSING"}`);
        if (names.length) {
          // F6 挂账：config 未部署期工具面落位盲区——name 合规放行，但落位由全局
          // worktree.directory=".." 保合规，未部署期可能落 opencode 内部存储；
          // 留痕升级条件＝发现落位漂移实例
          logF(`[${new Date().toISOString()}] native worktree_create allowed names=${names.join(",")} sid=${event?.sessionID ?? "MISSING"}`);
          if (event?.sessionID) {
            try {
              await registerWtCreate(event.sessionID, names);
            } catch (e) {
              logF(`[${new Date().toISOString()}] janitor register error sid=${event?.sessionID}: ${e?.message}`);
            }
          }
        }
        return; // execute 面已处置，不落 bash 命令反射
      }
      let block = "";
      let cmd = "";
      try {
        const tool = String(event?.tool || "").toLowerCase();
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
        // ⑤ commit 面：主仓直改兜底闸按 staged 变更集同谓词判定（真实 CLI/cron 非工具
        // 调用不经钩子不受影响）；触发判定容 git -C/--git-dir 全局旗标形态（isCommitCmd）
        if (!block && !WT_GATE_OFF && cmd.split(/\r?\n|&&|\|\||;|\||&/).some(isCommitCmd)) {
          // 独立 try（edit 面同形）：commit 面异常只放行自身，不得吞掉同命令尚未执行的
          // add 闸（化石标记咽喉）——B 册 F2
          try {
            // one-shot add＋commit / commit -a 系／--include／pathspec 直提：before 快照
            // staged 必空，退按全仓脏集判定（终闸 A/C 册 F1/F2）
            const scan = commitScan(cmd);
            const oneShot = /\bgit\s+add\b/.test(cmd) || (scan ? scan.oneShotFlag || scan.pathspec : false);
            block = await checkCommitFace(cmd, event?.sessionID ?? "", oneShot);
          } catch (e) {
            logF(`[${new Date().toISOString()}] wt-gate commit-face evaluation failed, fail-open: ${e?.message}`);
          }
        }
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

    // ⑥ wt-new 入册面（execute.after，观测面禁 throw——评估异常只留痕放行，edit 面同款纪律）
    ctx.tool.hook("execute.after", async (event) => {
      try {
        const tool = String(event?.tool || "").toLowerCase();
        if ((tool !== "bash" && tool !== "shell") || !event?.sessionID) return;
        // 触发留痕（ocr r1）：本腿建于 after 面——2026-12-09 实弹该面对 bash 未实证触发（见头部④），
        // saw 行证实/证伪派发，防腿静默 no-op（janitor saw-add 同款）
        const cmd = event?.input && typeof event.input === "object" ? String(event.input.command || "") : "";
        if (/\bwt-new\b/.test(cmd)) logF(`[${new Date().toISOString()}] wt-new after-face saw sid=${event.sessionID} cmd=${cmd.slice(0, 60).replace(/\s+/g, " ")}`); // 压行防日志多行注入（C册 r1）
        await registerWtNew(event.sessionID, event?.result);
      } catch (e) {
        logF(`[${new Date().toISOString()}] wt-new after-face evaluation failed, fail-open: ${e?.message}`);
      }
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
              sweepRegistry().catch((e) => logF(`[${new Date().toISOString()}] registry sweep crashed: ${e?.message}`));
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
