// git-guard-core.ts — git-guard L2 纯逻辑层（ag-6b2cc04d A1 拆层）：谓词库（WT_NAME_RE/
// name 校验/编码名/trivial numstat+porcelain 判定/commit 规范/isNoisePath）＋裁决函数
// （checkFrag/checkCommit/checkAdd/editGateDecide/checkCommitFace/sweepRegistry）＋契约
// 常量（jsonl 册路径 REG_PATH/调试留痕 LOG_DIR）。零 harness 依赖：仅 node 内建，禁
// opencode import 与会话/订阅/定时器语义（分层判据机械双查＝
// tests/git-guard-core-isolation-selftest.sh），供 opencode adapter 及未来 pi/dsh 适配器、
// issue-agent 跨语言引用。sid→目录解析一律上移 adapter（dir 注入式签名：
// checkAdd(frag, dir, cwd)／checkCommitFace(cmd, dir, oneShot)／editGateDecide(touched, dir)）；
// janitor 空闲巡检调度（定时器语义）留 adapter。行为零变更（纯搬移＋签名适配）。
// 文案挂账（预审 F4）：拒因文案含 opencode 专有措辞（KILL 的 opencode serve 指引、
// WT_FORMULA 引 strategy 插件）暂驻本层——L2 已知债，升级条件＝首个非 opencode adapter
// 接入时加文案注入缝；本单禁为缝扩 diff。

import { execFile } from "node:child_process";
import { appendFileSync, existsSync, mkdirSync, readFileSync, statSync } from "node:fs";
import { basename, dirname, resolve } from "node:path";

const capFifo = (c, max = 1024) => {
  if (c.size > max) c.delete(c.keys().next().value);
};

const DEBUG = process.env.GIT_GUARD_DEBUG === "1";
const tmpEnv = process.env.TMPDIR || "";
const TMP_ROOT = (tmpEnv.startsWith("/") ? tmpEnv : "/tmp").replace(/\/+$/, "");
export const LOG_DIR = `${TMP_ROOT}/opencode/git-guard`;

const logF = (line) => {
  try {
    mkdirSync(LOG_DIR, { recursive: true });
    appendFileSync(`${LOG_DIR}/guard-debug.log`, `${line}\n`);
  } catch {
    // logging is best-effort, never blocks gating
  }
};
const dbg = (line) => {
  if (!DEBUG) return;
  logF(`[${new Date().toISOString()}] ${line}`);
};

const KILL = `豁免仅服务级生效：opencode serve 进程 env 设 GIT_GUARD_OFF=1 并重启服务（全部 git 闸失效，自担风险并须向用户披露）；常规解法＝按上述指引清理文件后重试`;
const LINEAR = `[guard-v2.3] 线性历史铁律：禁 merge commit——git merge 须带 --ff-only 或 --squash（squash 整合不产生合并提交）；git pull 须带 --rebase/-r 或 --ff-only；--abort/--quit/--continue 不受限。来源 AGENTS.md「Git Worktree 铁律」（2026-12-09 用户裁定：多 agent 并行开发以 squash 整合）。`;
const WT_RULE = `worktree 铁律：须 ../\${REPO}__wt-\${TYPE}-\${BRIEF}__\${MMDDHHMM}[-4位随机]，签出于仓库同级父目录、路径禁斜杠。`;
// 工具面拒因（v2.7 翻转后拦截即教学）：字面违规/缺 name→教公式；变量间接→教公式＋shell 双出路
const WT_FORMULA = `name 铁律公式：<REPO>__wt-<TYPE>-<BRIEF>__<MMDDHHMM>[-4位随机]（例 coding-gates__wt-fix-bug__12240935-ab12），或 TYPE-BRIEF 编码（例 fix-login，strategy 插件代铸全公式落位），禁斜杠禁空白。`;
const WT_CREATE_DENY = (detail, dual) =>
  `[git-guard] worktree_create ${detail}。${WT_FORMULA}` +
  (dual
    ? `双出路：①改字面 name 直调本工具；②改走 shell 面 git worktree add ../<合规name> -b wt/<branch>（命令面守卫可见、janitor 可代管）。`
    : ``) +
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
  !/\s/.test(name) &&
  !name.includes("/") &&
  !name.includes("..") &&
  !name.includes("__wt-") &&
  name.length <= 200 &&
  name.includes("-") &&
  name.indexOf("-") > 0 &&
  name.indexOf("-") < name.length - 1;
// strategy 在场探针（终闸 A 册 W1）：编码名放行依赖 gy-worktree-strategy 代铸——部署面
// 缺席（未装/未重启）时放行会让 core 按原名落非公式树且两册全盲（游离清理体系），照旧拦＋教公式。
// 探针＝部署面文件存在性；文件在场但插件加载失败的 restart 窗口与 F6 落位盲区同级挂账
const STRATEGY_TS =
  process.env.WT_STRATEGY_TS || `${process.env.HOME}/.config/opencode/plugins/gy-worktree-strategy.ts`;
const strategyPresent = () => existsSync(STRATEGY_TS);

// worktree add 命令 → 路径 token（跳过旗标及旗标值）；无路径返回 ""
const worktreePathFromAdd = (t) => {
  const toks = t.trim().split(/\s+/);
  const ai = toks.indexOf("add");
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
  const out: ({ kind: "lit"; name: string } | { kind: "ind" } | { kind: "none" })[] = [];
  const re = /worktree_create\s*\(/g;
  // biome-ignore lint/suspicious/noAssignInExpressions: regex exec 迭代惯用法（终止条件即取值）
  for (let m: RegExpExecArray | null; (m = re.exec(text)); ) {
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
    const pi = toks.indexOf("push");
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

// piped git：失败/非零退出 resolve null，由调用方决定跳过语义（review-loop 同款）
const gitQuiet = (args) =>
  new Promise((resolveP) => {
    execFile("git", args, { maxBuffer: 16 * 1024 * 1024, timeout: 10_000, killSignal: "SIGKILL" }, (err, stdout) => {
      resolveP(err ? null : String(stdout ?? ""));
    });
  });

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
    n === ".review-loop" ||
    n.startsWith(".review-loop/") ||
    n === ".agent-experiences" ||
    n.startsWith(".agent-experiences/")
  );
};

// ⑥ wt-new 入册（v2.8）：解析结果输出中的 WT-REGISTER:<worktree绝对路径> 单行标记
// → 防伪后由 adapter 复用 janitor 入册（tag=wt-new，与 bash 面同待遇：代清/催办全覆盖）。
// 人类终端调用无钩子不入册——与一切人类操作同口径，人工清理（挂账）。输出多形状兼容
const wtRegisterPathsOf = (res) => {
  const r = res && typeof res === "object" ? res : {};
  const texts = [];
  if (typeof r.output === "string") texts.push(r.output); // 形状①：output 串
  if (r.metadata && typeof r.metadata === "object" && typeof r.metadata.output === "string")
    texts.push(r.metadata.output); // 形状②
  if (Array.isArray(r.content))
    for (const c of r.content) if (c?.type === "text" && typeof c.text === "string") texts.push(c.text); // 形状③ 文本块
  const out: string[] = [];
  for (const t of texts) {
    const re = /^WT-REGISTER:(.+)$/gm; // 行锚：父目录含空白也不截断
    // biome-ignore lint/suspicious/noAssignInExpressions: regex exec 迭代惯用法（终止条件即取值）
    for (let m: RegExpExecArray | null; (m = re.exec(t)); ) out.push(m[1].trim());
  }
  return out;
};

// ⑦ strategy 树 jsonl 册读侧（v2.9）：gy-worktree-strategy create/remove 双向 append
//（F6——strategy 走 server 内部 git 不经 bash，execute 面全盲）；本侧只读＋折叠＋代清。
// 路径与写侧同源（WT_FAMILY_REGISTRY 测试缝，缺省 XDG 数据目录）；撕裂/坏行跳过
//（O_APPEND 短行并发写可能交错）；防伪同 WT-REGISTER 腿（basename 过 wtNameOk＋主仓父目录同侧）
const REG_PATH =
  process.env.WT_FAMILY_REGISTRY ||
  `${process.env.XDG_DATA_HOME || `${process.env.HOME}/.local/share`}/opencode/wt-family-registry.jsonl`;
export { REG_PATH };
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
      let r: { op?: string; path?: string; root?: string; ts?: number };
      try {
        r = JSON.parse(l);
      } catch {
        continue;
      } // 撕裂尾行/坏行跳过（容忍契约）
      // 字段类型防伪（终闸 B6）：create 行 root/ts 类型不对即弃行——坏行 TypeError 瘫痪整轮 sweep／NaN 比较绕过龄宽限
      if (
        r &&
        (r.op === "tombstone" || (r.op === "create" && typeof r.root === "string" && typeof r.ts === "number")) &&
        typeof r.path === "string"
      )
        out.set(r.path, r);
    }
  } catch (e) {
    if (e?.code !== "ENOENT") logF(`[${new Date().toISOString()}] registry read error: ${e?.message}`);
  }
  return out; // path → 末行记录（create＝在册；tombstone＝已清）
};
// 空闲巡检追加读册代清（⑤谓词复用）：10min 龄宽限防「刚创建未动工的新树（恒净且==主干）
// 被他会话空闲秒清」；带外已清→册内补 tombstone；strategy 树无所属会话不可催办，
// 不可清者 dbg 留痕。调度（节流触发时机）留 adapter，本函数只带全局 5min 节流内护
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
      const dirty =
        st === null
          ? ["eval-lost"]
          : String(st)
              .split("\n")
              .filter((l) => l.trim() !== "")
              .map(porcelainPath)
              .filter((p) => !isNoisePath(p));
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
export { sweepRegistry };

// git add 冲突标记咽喉闸：add 是入库咽喉，化石标记（<{7}/>{7} 起行）在此拦，孤立
// ======= 是 setext/RST 分隔线放行；判例 INDEX 20261113-122423-d596 / 20261109-200732-8d41
const CONFLICT_LINE = /^<{7}( |$)|^>{7}( |$)/;
const denyAdd = (p, hits) =>
  `[git-guard] git add 拦截：${p} 第 ${hits.slice(0, 5).join(",")}${hits.length > 5 ? ` +${hits.length - 5}` : ""} 行含化石冲突标记（<<<<<<< / >>>>>>>）。解法：两侧条目取并集后清除全部标记行再入库（判例 INDEX 20261113-122423-d596 / 20261109-200732-8d41）。${KILL}`;
const markerHits = (abs) => {
  try {
    if (statSync(abs).size > 8_388_608) return []; // shortcut: >8MB 不整读防宿主 OOM，升级条件：大文件带标记漏拦事故
    return readFileSync(abs, "utf8")
      .split(/\r?\n/)
      .flatMap((l, i) => (CONFLICT_LINE.test(l) ? [i + 1] : []));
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
// add 片段裁决（dir 注入式适配，ag-6b2cc04d）：sess＝会话目录（adapter 解析注入——
// 原会话目录查询上移）。目录锚：①本 add 片段前最后一个静态 cd 目标（绝对即用，相对对
// 会话目录解析）②session location——命令内 cd 跨仓后真实 cwd≠会话目录，单靠②会放行
//（ag-276e7d 真机探针）；双缺 skip 照旧
const checkAdd = async (frag, sess, cwd = "") => {
  let dir = "";
  if (cwd.startsWith("/")) dir = cwd;
  else dir = cwd && sess ? resolve(sess, cwd) : sess;
  if (!dir) return "";
  const toks = frag.trim().split(/\s+/);
  const explicit = [];
  let afterDD = false;
  const ai = toks.indexOf("add");
  if (ai === -1) return ""; // 无 add 位置 token：词序列误中（如 grep "git add"）非真 add
  for (let i = ai + 1; i < toks.length; i++) {
    const x = toks[i];
    if (!afterDD && x === "--") {
      afterDD = true;
      continue;
    }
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
  let files = 0,
    lines = 0;
  const num = await gitQuiet(["-C", root, "-c", "core.quotepath=false", "diff", "--numstat", ref]);
  if (num === null) return null;
  for (const l of num.split("\n")) {
    const e = numstatFold(l);
    if (!e || isNoisePath(e.path)) continue;
    files++;
    lines += e.add + e.del;
  }
  return { files, lines };
};
// 全仓脏集：tracked numstat（vs HEAD 含 staged）＋untracked porcelain 整集；unborn
// HEAD 退化为全按 porcelain 计不抛错；status 失联 → null（调用方 fail-open）
const dirtySet = async (root) => {
  let files = 0,
    lines = 0;
  const tracked = await numstatSum(root, "HEAD");
  if (tracked !== null) {
    files += tracked.files;
    lines += tracked.lines;
  }
  const st = await gitQuiet(["-C", root, "-c", "core.quotepath=false", "status", "--porcelain", "-uall"]);
  if (st === null) return null;
  const unborn = tracked === null;
  for (const l of st.split("\n")) {
    if (!l.trim()) continue;
    const p = porcelainPath(l);
    if (isNoisePath(p)) continue;
    if (unborn || l.startsWith("?? ")) {
      // 正常仓只补 "??"（tracked 已在 numstat）；unborn 全计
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
// edit/write/batch_edit 面裁决（dir 注入式适配，ag-6b2cc04d）：touched＝已滤噪声的触及
// 路径集，sess＝会话目录（adapter 解析注入——原会话目录查询上移）；batch_edit 多仓逐判，
// 任一仓超限即拦；评估异常由 adapter 面 fail-open 包裹
const editGateDecide = async (touched, sess) => {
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
  for (const root of roots) {
    // batch_edit 多仓逐判，任一仓超限即拦
    if (await isWorktreeEnv(root)) continue; // worktree env 恒放行
    const d = await dirtySet(root);
    if (d === null) continue; // 评估异常 fail-open
    if (WTG_TRIVIAL(d)) continue;
    return WTG_DENY(d.files, d.lines, false);
  }
  return "";
};
export { touchedPathsOf, isNoiseTouched, editGateDecide };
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
// commit 面裁决（dir 注入式适配，ag-6b2cc04d）：sess＝会话目录（adapter 解析注入）；
// 锚优先级＝-C 目标 > cd 静态锚 > 会话目录；one-shot 退按全仓脏集；空 staged＝Trivial
const checkCommitFace = async (cmd, sess, oneShot) => {
  const cwd = cdAnchorOf(cmd);
  const gc = gitCOf(cmd);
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
  if (
    gd !== null &&
    (existsSync(resolve(root, gd.trim(), "SQUASH_MSG")) || existsSync(resolve(root, gd.trim(), "MERGE_MSG")))
  )
    return "";
  const d = oneShot ? await dirtySet(root) : await numstatSum(root, "--cached"); // --cached 对 unborn HEAD 即对空树（实测可用）
  if (d === null) return ""; // 评估异常 fail-open
  if (WTG_TRIVIAL(d)) return "";
  return WTG_DENY(d.files, d.lines, !oneShot);
};
export { checkFrag, checkCommit, checkAdd, checkCommitFace, cdTargetOf };

// commit 命令扫描（终闸 A/C 册 F1/F2）：commit 后①非旗标位置 token＝pathspec 直提
// ②--all／-a 系旗标（-am/-uia）③--include[=]——皆「执行时才暂存」的 one-shot 形态
//（before 快照 staged 必空）。值参吞值：对称引号值跨 token 吞至闭引号（-m 多词消息
// 不得误判——case f 兼容前提），全命令 token 走（同 checkCommit 口径）
const COMMIT_VALUE_FLAGS = new Set([
  "-m",
  "--message",
  "-F",
  "--file",
  "-C",
  "-c",
  "--reedit-message",
  "--author",
  "--date",
  "--fixup",
  "--squash",
]);
const commitScan = (cmd) => {
  const toks = String(cmd).trim().split(/\s+/);
  const ci = toks.indexOf("commit");
  if (ci === -1) return null;
  const out = { pathspec: false, oneShotFlag: false };
  let quote = "",
    expectVal = false;
  for (let i = ci + 1; i < toks.length; i++) {
    const x = toks[i];
    if (quote) {
      // 引号值未闭：吞至闭引号 token
      if (x.endsWith(quote)) quote = "";
      continue;
    }
    if (expectVal) {
      expectVal = false;
      if (/^["']/.test(x) && !x.endsWith(x[0])) quote = x[0];
      continue;
    }
    if (x.startsWith("-")) {
      if (x === "--all" || /^-[a-z]*a[a-z]*$/i.test(x) || x === "--include" || x.startsWith("--include="))
        out.oneShotFlag = true;
      if (COMMIT_VALUE_FLAGS.has(x) || /^-[a-z]*[mCFcS]$/i.test(x) || x === "--include") expectVal = true; // -am/-cm 组合旗标尾值参同吞
      continue;
    }
    out.pathspec = true;
  }
  return out;
};
export { commitScan };

// git 子命令判定（容 -C/--git-dir 全局旗标形态——\bgit\s+commit\b 在彼失配，C 册 F1）
const GIT_GLOBAL_VALUE_FLAGS = new Set(["-C", "--git-dir", "--work-tree", "--namespace"]);
const isCommitCmd = (t) => {
  const toks = String(t).trim().split(/\s+/);
  const gi = toks.indexOf("git");
  if (gi === -1) return false;
  let expectVal = false;
  for (let i = gi + 1; i < toks.length; i++) {
    const x = toks[i];
    if (expectVal) {
      expectVal = false;
      continue;
    }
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
export { isCommitCmd };
export { WT_CREATE_DENY };
export {
  wtNameOk,
  encodingOk,
  strategyPresent,
  worktreePathFromAdd,
  wtCreateNamesOf,
  wtRegisterPathsOf,
  porcelainPath,
  isNoisePath,
  gitQuiet,
  logF,
  dbg,
  capFifo,
};
