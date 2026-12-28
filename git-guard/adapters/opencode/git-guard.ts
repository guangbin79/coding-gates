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
// 分层（ag-6b2cc04d A1，2026-12-24）：本文件＝L3 opencode 钩子翻译层——execute.before/after
// 挂载、tool 拦截分桶、janitor 空闲巡检调度（定时器/订阅语义）、sid→目录解析（ctx 会话
// 查询，dirOf 带缓存＋sessDirOf fresh）；谓词/裁决/契约常量在 ../core/git-guard-core.ts
// （L2 纯逻辑，零 harness 依赖，dir 注入式签名）。行为零变更。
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

import { existsSync } from "node:fs";
import { basename, dirname, resolve } from "node:path";
import {
  capFifo,
  dbg,
  encodingOk,
  gitQuiet,
  isCommitCmd,
  isNoisePath,
  isNoiseTouched,
  logF,
  porcelainPath,
  strategyPresent,
  sweepRegistry,
  touchedPathsOf,
  wtCreateNamesOf,
  wtNameOk,
  wtRegisterPathsOf,
  worktreePathFromAdd,
  checkAdd,
  checkCommit,
  checkCommitFace,
  checkFrag,
  cdTargetOf,
  commitScan,
  editGateDecide,
  WT_CREATE_DENY,
} from "../../core/git-guard-core";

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
    const WT_GATE_OFF = process.env.GIT_GUARD_WT_GATE_OFF === "1";

    // sid→目录解析（L3 专责，ag-6b2cc04d 拆层上移面）：ctx 会话查询
    const sessionDirs = new Map(); // sid -> session directory（路径解析基）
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
    const sessDirOf = async (sid) => {
      const s = sid ? await ctx.session.get({ sessionID: sid }) : null;
      return s?.location?.directory || s?.directory || "";
    };

    // ---- janitor：worktree 用毕清理（④）——会话内存册与催办（L3 态，核心裁决在 core）----
    const wtBySid = new Map(); // sid -> Map<absPath, {mainRoot, ts}>
    const nudgedAt = new Map(); // sid -> last nudge ts（催办冷却）
    const idleTimers = new Map(); // sid -> pending Timeout

    const registerWt = (sid, mainRoot, absp, tag = "v2.3") => {
      if (!wtBySid.has(sid)) wtBySid.set(sid, new Map());
      capFifo(wtBySid);
      wtBySid.get(sid).set(absp, { mainRoot, ts: Date.now(), pending: true });
      logF(`[${new Date().toISOString()}] janitor registered (${tag}) ${absp} sid=${sid}`); // 低频事件，无条件留痕（可观测性；tag 区分注册面，F6 排查用）
    };
    const registerWorktree = async (sid, cmd) => {
      try {
        const path = worktreePathFromAdd(cmd);
        if (!path?.startsWith("../") || !wtNameOk(path.slice(3))) return;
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
          if (!base.startsWith(`${repo}__wt-`) || !wtNameOk(base)) continue;
          registerWt(sid, root.trim(), `${parent}/${base}`, "wt-new");
        }
      } catch (e) {
        logF(`[${new Date().toISOString()}] janitor wt-new register error sid=${sid}: ${e?.message}`);
      }
    };

    const evaluateClean = async (id) => {
      try {
        const wts = wtBySid.get(id);
        if (!wts?.size) return;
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
          const realDirty = st
            .split("\n")
            .filter((l) => l.trim() !== "")
            .map(porcelainPath)
            .filter((p) => !isNoisePath(p));
          if (realDirty.length) {
            nudges.push({
              absp,
              why: `树未净（未提交：${realDirty.slice(0, 3).join(",")}${realDirty.length > 3 ? ` +${realDirty.length - 3}` : ""}）`,
            });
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
      // ---- ⑤ edit/write/batch_edit 面：主仓直改兜底闸——独立段 fail-open，bash 面零触碰
      const tool0 = String(event?.tool || "").toLowerCase();
      if (!WT_GATE_OFF && (tool0 === "edit" || tool0 === "write" || tool0 === "batch_edit")) {
        const a = event?.input && typeof event.input === "object" ? event.input : {};
        const touched = touchedPathsOf(a, tool0).filter((p) => !isNoiseTouched(p));
        let eblock = "";
        if (touched.length) {
          // 纯自噪声路径放行（janitor 同口径）
          try {
            eblock = await editGateDecide(touched, await sessDirOf(event?.sessionID || ""));
          } catch (e) {
            logF(`[${new Date().toISOString()}] wt-gate edit-face evaluation failed, fail-open: ${e?.message}`);
          }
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
        const names = [];
        const encNames = []; // 编码名 accept 集（v2.9）：留痕＋不登记内存册，jsonl 由 strategy 侧另录
        let wblock = "";
        try {
          for (const c of wtCreateNamesOf(String(event.input.code))) {
            if (c.kind === "lit" && (wtNameOk(c.name) || (strategyPresent() && encodingOk(c.name)))) {
              if (wtNameOk(c.name))
                names.push(c.name); // 全公式：内存册照旧；编码名走 encNames（jsonl 由 strategy 侧另录，防双册幻影）
              else encNames.push(c.name);
              continue;
            }
            if (c.kind === "ind")
              dbg(`anchor-fallback wt-create name 间接，无法静态取字面: ${String(event.input.code).slice(0, 80)}`);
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
          logF(
            `[${new Date().toISOString()}] native worktree_create encoding accepted names=${encNames.join(",")} (strategy-owned, jsonl 入册) sid=${event?.sessionID ?? "MISSING"}`,
          );
        if (names.length) {
          // F6 挂账：config 未部署期工具面落位盲区——name 合规放行，但落位由全局
          // worktree.directory=".." 保合规，未部署期可能落 opencode 内部存储；
          // 留痕升级条件＝发现落位漂移实例
          logF(
            `[${new Date().toISOString()}] native worktree_create allowed names=${names.join(",")} sid=${event?.sessionID ?? "MISSING"}`,
          );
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
            block = await checkCommitFace(cmd, await sessDirOf(event?.sessionID ?? ""), oneShot);
          } catch (e) {
            logF(`[${new Date().toISOString()}] wt-gate commit-face evaluation failed, fail-open: ${e?.message}`);
          }
        }
        // git add 咽喉闸：逐含-add 分片检查（await 钩子内，同 janitor 注册纪律）。
        // 目录态线性扫描：cd 片段更新目录态、add 片段消费当前态（即本片段前最后一个
        // cd）；锚解析在 checkAdd；无 sessionID 时静态 cd 锚仍生效（ag-276e7d）
        if (!block && /\bgit\s+add\b/.test(cmd)) {
          if (!event?.sessionID)
            logF(
              `[${new Date().toISOString()}] add-gate: bash before 无 sessionID，仅 cd 锚生效（可观测性，同 saw-add 缝）`,
            );
          const sess = await sessDirOf(event.sessionID || ""); // 会话目录一次解析注入（ag-6b2cc04d：dir 注入式签名）
          let cwd = ""; // ""=未见静态 cd → checkAdd 回退会话目录
          for (const frag of cmd.split(/\r?\n|&&|\|\||;|\||&/)) {
            const t = frag.trim();
            if (!t) continue;
            if (/^cd(\s|$)/.test(t)) {
              const d = cdTargetOf(t);
              if (d !== null) cwd = d.startsWith("/") || !cwd ? d : resolve(cwd, d);
              continue;
            }
            if (!/\bgit\s+add\b/.test(t)) continue;
            block = await checkAdd(t, sess, cwd);
            if (block) break;
          }
        }
        // 可观测性：worktree add 命令的 hook 触发与 sessionID 在场性（bash before 事件
        // 是否携带 sessionID 未实证——req-gate 实证仅覆盖 write 面，2026-12-09）
        if (/\bgit\s+worktree\s+add\b/.test(cmd)) {
          logF(
            `[${new Date().toISOString()}] janitor saw-add sid=${event?.sessionID ?? "MISSING"} cmd=${cmd.slice(0, 60)}`,
          );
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
        if (/\bwt-new\b/.test(cmd))
          logF(
            `[${new Date().toISOString()}] wt-new after-face saw sid=${event.sessionID} cmd=${cmd.slice(0, 60).replace(/\s+/g, " ")}`,
          ); // 压行防日志多行注入（C册 r1）
        await registerWtNew(event.sessionID, event?.result);
      } catch (e) {
        logF(`[${new Date().toISOString()}] wt-new after-face evaluation failed, fail-open: ${e?.message}`);
      }
    });

    // 空闲门（settle-auto 同款）：回合完成不立即巡检，空闲 ≥IDLE_MIN_MS 才跑。
    // 调度语义（订阅＋定时器）＝L3 专责；裁决体 evaluateClean（会话册）在上门、
    // sweepRegistry（jsonl 全局册）在 core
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
              evaluateClean(id).catch((e) =>
                logF(`[${new Date().toISOString()}] eval crashed sid=${id}: ${e?.message}`),
              );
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
