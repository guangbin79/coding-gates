// config-restart-nudge.ts — OpenCode V2 plugin: 监视 OpenCode 配置/插件/MCP 面，
// 变更后向最近活跃会话注入一条「须 opencode service restart」提醒。
// 规则源：.agent/README.md「改插件/配置后的生效纪律（2026-10-18 实证）」——配置/插件/MCP 变更后必须
// `opencode service restart`（TUI 重启不重载常驻 server，插件模块缓存持旧；事故立规）。
//
// 设计（借 review-loop-trigger 的实证模式，2026-10-20）：
// - V2 plain-object 导出 { id, setup(ctx) }；BUILTIN-ONLY imports（本文件经 symlink
//   挂入 ~/.config/opencode/plugins/，realpath 落在 dotfiles，无 node_modules，仅 node:* 可解析）。
// - fs.watch 非递归两层：①配置根（opencode.json/service.json/package*.json 直触 +
//   plugins/ 目录条目事件=挂接/卸载）②plugins 条目的 realpath 目录——插件文件是
//   symlink（源在 dotfiles），经 symlink 的内容写入落在目标目录，必须 watch 源侧才收得到；
//   realpath 随挂接拓扑走（分支期=worktree，回并后=master），重启即重算。
// - 防抖（默认 3s：git 批量操作/编辑器原子写会连发事件）＋冷却（默认 10min 防骚扰）
//   ＋指纹去重（2026-10-24：同一「文件集+mtime」经 XDG state 全局只播一次——多进程实例
//   各自 watcher 会重复投递同一变更，21 连发实证；文件重写 mtime 变即新指纹照常播）。
// - nudge 目标＝最近一次 execution.succeeded 的会话；是子会话则上溯父会话（≤3 跳）。
// - 日志只写 XDG state——绝不在被监视目录内写任何文件（自触发环防线）。
// - 已知盲区：①commands//skills 内容变更不可见（非递归根监视只看根文件条目，realpath 层仅
//   plugins——commands/skills 变更若也需 restart 则为本盲区，规则原文限定 配置/插件/MCP）；
//   ②MCP 走 node_modules 直装不经 package.json 的变更不可见（钉版本契约下不存在）。
//   watcher error / 拓扑迁移（worktree→master）经 rescan() 自愈重建，不再依赖重启。
//
// Kill switch: RESTART_NUDGE_OFF=1 → setup 注册零 watcher（插件惰性）。
// 测试缝：RESTART_NUDGE_WATCH_DIR（默认 ~/.config/opencode）、
//         RESTART_NUDGE_DEBOUNCE_S（默认 3）、RESTART_NUDGE_COOLDOWN_S（默认 600）。
// 调试：RESTART_NUDGE_DEBUG=1 → 行为/错误落 ${XDG_STATE_HOME:-~/.local/state}/opencode-restart-nudge.log。
//
// 重启拦截闸（2026-01-02 增设）：重启/停服前先分析是否打断在跑会话——execute.before 挂 bash/shell 面，
// 识别 opencode service restart/stop（绝对/相对路径、env 前缀、export、&&/;/|/|| 多段、bash/sh -c 内嵌；
// 引号感知切分——echo/grep/status/--help 文本与查询不误拦）；命中即读名册，busy 且写入进程仍活的会话
// 在场 → throw 拦截并列明细（sessionID＋session.get best-effort 标题/目录＋时长，失败不阻断），用户明确
// 同意（OPENCODE_RESTART_CONSENT=1，=0/false 非同意，严禁模型擅自加）才放行；无 busy 放行＋debug；
// 名册非 ENOENT 错/内部异常 → fail-open 放行＋无条件日志（房屋模式）。仅 ctx?.tool?.hook 在场注册；
// Kill switch: RESTART_GATE_OFF=1。
//
// 重启恢复（2026-11-11 增设，TDD 先红后绿）：
// - opencode serve 重启会打断执行中的会话（shell/构建任务）；本插件经 XDG state 名册
//   （opencode-restart-resume.json，per-sid 墓碑 {ts, state:"busy"|"resume"|"gone"}）记账，
//   boot 时原子认领＝renameSync(名册, 同目录 .claimed)——覆盖旧 claim 即自然 GC，多 opencode
//   进程并发 boot 唯一赢家执行恢复；认领后按 ts 升序逐会话注入「先核对现场再继续」。
// - 语义关键（TDD 红线）：优雅关机先发 interrupted(reason=shutdown) 再死——名册若只做减法
//   （succeeded/failed/idle→gone）会被清空，必须移入 resume；硬崩溃无任何事件、busy 原样
//   留盘同样被 boot 认领——两种死法都覆盖。user/inactivity/superseded 打断＝用户本就想停，
//   记 gone 永不复活。
// - 记账＝跨进程尽力而为：写前读旧档、per-sid 新 ts 胜再原子写（tmp+rename，复用 seenWrite
//   模式）；无锁并发写仍可丢更新，可接受（漏记＝不复活，多记＝多一条提醒）。
// - pid 探活守卫（2026-11-12 热重载误报事故）：setup() 不止 boot 时跑——配置保存/新项目发现
//   会热重载插件（23h 实测 setup ~136 次 vs 服务进程仅 boot 1 次），热重载被当成重启即向写入者
//   仍存活的 busy 会话群发误报。墓碑记写入进程 pid，boot 认领时 kill(pid,0) 探活：写入者仍活
//   ＝未重启，跳过该条；ESRCH＝真死照常恢复；无 pid 旧档保守按死（保恢复语义）。
// - Kill switch：RESTART_RESUME_OFF=1 → 不记账、boot 不恢复、不认领（名册原样留给后续 boot）。
// - 测试缝：RESTART_RESUME_RETRY_MS（注入失败重试间隔 ms，默认 30000，单会话限 5 次重试）。

import {
  appendFileSync,
  readdirSync,
  realpathSync,
  renameSync,
  statSync,
  watch,
  readFileSync,
  writeFileSync,
} from "node:fs";
import { createHash } from "node:crypto";
import { homedir } from "node:os";
import { join } from "node:path";

const secsMs = (v, fallbackMs) => {
  const n = Number.parseInt(String(v ?? ""), 10);
  return Number.isSafeInteger(n) && n >= 0 ? n * 1000 : fallbackMs;
};

// pid 探活守卫（见头部「重启恢复」设计段）：写入进程仍活＝服务未重启，跳过恢复注入。
// 不做 pid 复用防护：复用窗口内误判「活」仅漏一条提醒，可接受。
const writerAlive = (pid) => {
  if (!Number.isSafeInteger(pid) || pid <= 0) return false; // 缺失/非法＝旧档，保守按死
  try {
    process.kill(pid, 0);
    return true;
  } catch (e) {
    return e?.code === "EPERM"; // ESRCH＝死；EPERM＝他人进程仍活；其他异常保守按死
  }
};

const INTERESTING = new Set(["opencode.json", "service.json", "package.json", "package-lock.json"]);
const interesting = (p) => INTERESTING.has(String(p).split("/").pop() || "") || p.includes("/plugins");

export default {
  id: "config-restart-nudge",
  setup(ctx) {
    if (process.env.RESTART_NUDGE_OFF === "1") return;

    const root = process.env.RESTART_NUDGE_WATCH_DIR || join(homedir(), ".config/opencode");
    const debounceMs = secsMs(process.env.RESTART_NUDGE_DEBOUNCE_S, 3_000);
    const cooldownMs = secsMs(process.env.RESTART_NUDGE_COOLDOWN_S, 600_000);

    const stateDir = process.env.XDG_STATE_HOME || join(homedir(), ".local/state");
    const logPath = join(stateDir, "opencode-restart-nudge.log");
    const log = (level, line) => {
      try {
        appendFileSync(logPath, `${new Date().toISOString()} ${level} ${line}\n`);
      } catch {
        /* best-effort：日志失败绝不影响监视 */
      }
    };
    const dbg = (line) => {
      if (process.env.RESTART_NUDGE_DEBUG === "1") log("dbg", line);
    };

    // ---- 重启恢复：名册记账（boot 认领恢复见下，设计见头部）----
    const rosterPath = join(stateDir, "opencode-restart-resume.json");
    const claimPath = `${rosterPath}.claimed`;
    const resumeOff = process.env.RESTART_RESUME_OFF === "1";
    const retryRaw = Number.parseInt(String(process.env.RESTART_RESUME_RETRY_MS ?? ""), 10);
    const resumeRetryMs = Number.isSafeInteger(retryRaw) && retryRaw >= 0 ? retryRaw : 30_000;
    const rosterRead = () => {
      try {
        const v = JSON.parse(readFileSync(rosterPath, "utf8"));
        return v && typeof v === "object" && !Array.isArray(v) ? v : {};
      } catch {
        return {};
      }
    };
    const rosterWrite = (sid, state) => {
      if (resumeOff) return;
      try {
        // 跨进程 last-writer 丢更新缓解（尽力而为语义）：写前重读旧档，per-sid 新 ts 胜再原子写；
        // ts 单调 +1 保同 ms 内因果序（started→succeeded 同毫秒不丢终态，ocr 终修）
        const roster = rosterRead();
        const prev = roster[sid];
        const ts = Math.max(Date.now(), (prev && typeof prev === "object" ? Number(prev.ts) || 0 : 0) + 1);
        roster[sid] = { ts, state, pid: process.pid };
        const tmp = `${rosterPath}.${process.pid}.tmp`;
        writeFileSync(tmp, JSON.stringify(roster));
        renameSync(tmp, rosterPath);
      } catch {
        /* best-effort：记账失败＝该会话可能不被复活，可接受 */
      }
    };

    // ---- 重启拦截闸（execute.before，bash/shell 面，2026-01-02 增设）：重启/停服前分析是否打断在跑会话 ----
    // 命中 opencode service restart/stop → 读名册，busy 且写入进程仍活的会话在场即 throw 拦截并列明细；
    // 用户明确同意（OPENCODE_RESTART_CONSENT=1，=0/false 非同意）放行；无 busy 放行＋debug；
    // 名册非 ENOENT 错误/内部异常 → fail-open 放行＋无条件日志（房屋模式）。kill switch: RESTART_GATE_OFF=1。
    if (process.env.RESTART_GATE_OFF !== "1" && typeof ctx?.tool?.hook === "function") {
      // 引号/转义感知切分：段分隔（换行、&&/||/;/|/&）与 token 均不在引号内断开；\x 转义对原样入 token
      // 不拆段——echo "opencode service restart" 文本、echo a\; x 转义均不误拦
      const segments = (cmd) => {
        const segs = [];
        let cur = [];
        let tok = "";
        let q = "";
        const endTok = () => {
          if (tok) cur.push(tok);
          tok = "";
        };
        const endSeg = () => {
          endTok();
          if (cur.length) segs.push(cur);
          cur = [];
        };
        const s = String(cmd);
        for (let i = 0; i < s.length; i++) {
          const c = s[i];
          if (q) {
            tok += c;
            if (c === q) q = "";
          } else if (c === '"' || c === "'") {
            tok += c;
            q = c;
          } else if (c === "\\") {
            if (s[i + 1] === "\n") {
              i += 2; // bash 续行符：吞掉 \<LF>，两行拼一条命令
            } else {
              tok += c;
              if (i + 1 < s.length) {
                tok += s[i + 1];
                i++;
              }
            }
          } else if (c === "\n" || c === ";" || c === "|" || c === "&") {
            endSeg();
            if (c !== "\n" && s[i + 1] === c) i++;
          } else if (/\s/.test(c)) endTok();
          else tok += c;
        }
        endSeg();
        return segs;
      };
      // 还原 token 本体：反复剥引号与包裹语法（$()/反引号/子壳括号/转义反斜杠）
      const norm = (t) => {
        let v = String(t);
        for (;;) {
          const s = v.replace(/^["'`$({[\\]+/, "").replace(/["'`)}\];]+$/, "");
          if (s === v) return v;
          v = s;
        }
      };
      // 前缀位扫描：透明启动器（含 exec/command/setsid/timeout/stdbuf/doas）与 env 赋值逐个走；
      // launcher 后的旗标串不令扫描早停，带值旗标按启动器区分连值跳（sudo -u／nice -n／env -u／
      // timeout -k／doas -u；sudo -n 等无值旗标不跳），timeout 首个位置参数恒为时长。
      // consent 仅 =1 算（=0/false/其他非同意，剥引号不剥包裹符）；exported＝本段 consent 带 export 前缀；
      // noop＝command -v 只打印不执行
      const PREFIX = new Set([
        "export",
        "env",
        "nohup",
        "nice",
        "sudo",
        "time",
        "exec",
        "command",
        "setsid",
        "timeout",
        "stdbuf",
        "doas",
      ]);
      const VAL_FLAG = new Set([
        "sudo: -u",
        "sudo: --user",
        "nice: -n",
        "nice: --adjustment",
        "env: -u",
        "env: --unset",
        "timeout: -k",
        "timeout: --kill-after",
        "doas: -u",
        "stdbuf: -o",
        "stdbuf: -i",
        "stdbuf: -e",
      ]);
      const prefixScan = (seg) => {
        let consent = false;
        let exported = false;
        let noop = false;
        let launcher = "";
        let needDur = false;
        let i = 0;
        while (i < seg.length) {
          const t = seg[i];
          const m = /^OPENCODE_RESTART_CONSENT=(.*)$/.exec(t);
          if (m) {
            const ok = m[1].replace(/^["']+/, "").replace(/["']+$/, "") === "1";
            consent = consent || ok;
            exported = exported || (ok && seg.slice(0, i).includes("export"));
            i++;
          } else if (PREFIX.has(t)) {
            launcher = t;
            needDur = t === "timeout";
            i++;
          } else if (/^[A-Za-z_][A-Za-z0-9_]*=/.test(t)) {
            i++;
          } else if (launcher && t.startsWith("-")) {
            if (launcher === "command" && (t === "-v" || t === "-V")) noop = true;
            i++;
            if (VAL_FLAG.has(`${launcher}: ${t}`) && i < seg.length && !seg[i].startsWith("-")) i++;
          } else if (launcher === "timeout" && needDur) {
            needDur = false;
            i++; // timeout 首个位置参数＝时长
          } else break;
        }
        return { consent, exported, noop, i };
      };
      // 名册 busy 扫描：ENOENT＝无在册 → 空；其余读/解析错误上抛 → 外层 fail-open＋无条件日志
      const busyList = () => {
        let raw = "";
        try {
          raw = readFileSync(rosterPath, "utf8");
        } catch (e) {
          if (e?.code === "ENOENT") return [];
          throw e;
        }
        const v = JSON.parse(raw); // 损坏档 throw → fail-open
        if (!v || typeof v !== "object" || Array.isArray(v)) return [];
        return Object.entries(v)
          .filter(([sid, t]) => !!sid && t && typeof t === "object" && t.state === "busy" && writerAlive(t.pid))
          .map(([sid, t]) => ({ sid, ts: Number(t.ts) || 0 }));
      };
      // 命中＋同意一并分析：consent 只累计到命中段及之前（同段前缀赋值恒有效；跨段仅 export 前缀
      // 生效——子进程只继承 export），bash/sh/zsh -c 与 eval 内嵌脚本、$()/反引号替换内容递归。
      // 子上下文（替换体/内嵌脚本）自身不向外传播 consent/exported（子壳 export 不影响父壳）。
      // 最内层迭代剥析 $()/反引号（单引号内＝字面文本只剥语法不递归，双引号内会执行照常递归）；
      // 每轮严格缩短输入必终止。
      const quoteAt = (s, pos) => {
        let q = "";
        for (let i = 0; i < pos; i++) {
          const c = s[i];
          if (c === "\\") i++;
          else if (q) {
            if (c === q) q = "";
          } else if (c === '"' || c === "'") q = c;
        }
        return q;
      };
      const analyze = (cmd, inherited = false) => {
        let exported = inherited;
        let rest = String(cmd);
        for (;;) {
          const m = /`[^`]*`|\$\([^()]*\)/.exec(rest);
          if (!m) break;
          const body = m[0].startsWith("$(") ? m[0].slice(2, -1) : m[0].slice(1, -1);
          if (quoteAt(rest, m.index) === "'") {
            rest = rest.slice(0, m.index) + body + rest.slice(m.index + m[0].length);
          } else {
            const r = analyze(body, exported);
            if (r.hit) return r;
            rest = `${rest.slice(0, m.index)} ${rest.slice(m.index + m[0].length)}`;
          }
        }
        for (const seg of segments(rest)) {
          const p = prefixScan(seg);
          if (p.noop) continue; // command -v 只打印路径，段内不可能执行 opencode
          const base = norm(seg[p.i] || "")
            .split("/")
            .pop();
          if (
            base === "opencode" &&
            norm(seg[p.i + 1] || "") === "service" &&
            ["restart", "stop"].includes(norm(seg[p.i + 2] || ""))
          )
            return { hit: true, consent: p.consent || exported };
          if (p.exported) exported = true;
          if (/^(bash|sh|zsh|eval)$/.test(base || "")) {
            const ci = seg.findIndex((t, j) => j > p.i && !t.startsWith("-"));
            const flags = seg.slice(p.i + 1, ci);
            if (ci > p.i && (base === "eval" || (flags.length > 0 && flags.every((t) => t.startsWith("-"))))) {
              const r = analyze(seg.slice(ci).map(norm).join(" "), exported || p.consent);
              if (r.hit) return r;
            }
          }
        }
        return { hit: false, consent: exported };
      };
      ctx.tool.hook("execute.before", async (event) => {
        let block = "";
        try {
          const tool = String(event?.tool || "").toLowerCase();
          if (tool !== "bash" && tool !== "shell") return;
          const cmd = event?.input && typeof event.input === "object" ? String(event.input.command || "") : "";
          if (!cmd) return;
          const r = analyze(cmd);
          if (!r.hit) return;
          if (r.consent) {
            dbg(`restart allowed by explicit consent: ${cmd}`);
            return;
          }
          const busy = busyList();
          if (!busy.length) {
            dbg(`restart allowed, no busy sessions: ${cmd}`);
            return;
          }
          const lines = [];
          for (const b of busy) {
            const parts = [];
            try {
              const s = await ctx.session.get({ sessionID: b.sid });
              if (s?.title) parts.push(`标题「${s.title}」`);
              if (s?.directory) parts.push(`目录 ${s.directory}`);
            } catch {
              /* best-effort：会话明细不可得不阻断拦截 */
            }
            if (b.ts > 0) {
              const mins = Math.round((Date.now() - b.ts) / 60000);
              parts.push(mins >= 1 ? `已运行约 ${mins} 分钟` : "刚刚开始执行");
            }
            lines.push(`- ${b.sid}${parts.length ? `（${parts.join(" · ")}）` : ""}`);
          }
          block =
            `[config-restart-nudge] 已拦截重启/停服：OpenCode 有 ${busy.length} 个会话任务正在执行，重启会打断它们：\n` +
            `${lines.join("\n")}\n` +
            "除非用户明确同意重启，否则禁止执行。放行方式：先征得用户明确同意，再在命令前附加环境变量执行，" +
            "如 `OPENCODE_RESTART_CONSENT=1 opencode service restart`；严禁未经用户明确同意擅自添加该环境变量。";
        } catch (e) {
          log("error", `restart-gate evaluation failed, fail-open: ${e?.message}`);
          return;
        }
        if (block) throw new Error(block);
      });
    }

    // ---- watch 集构建：配置根 ＋ plugins 条目的 realpath 目录（symlink 源侧）----
    const watchers = new Map(); // dir -> FSWatcher
    const addWatch = (dir) => {
      if (watchers.has(dir)) return;
      try {
        const w = watch(dir, { persistent: false }, (evType, filename) => {
          if (!filename) return;
          const p = `${dir}/${filename}`;
          if (!interesting(p)) return;
          dbg(`change ${evType} ${p}`);
          note(p);
        });
        w.on("error", (e) => {
          log("error", `watcher ${dir}: ${e?.message}`);
          try {
            w.close();
          } catch {
            /* noop */
          }
          watchers.delete(dir);
          scan(); // ocr#2：目录删除/拓扑迁移（worktree→master）后重建 watch 集，而非静默失能
        });
        watchers.set(dir, w);
      } catch (e) {
        log("error", `watch ${dir} failed: ${e?.message}`);
      }
    };
    const scan = () => {
      addWatch(root);
      try {
        const pdir = `${root}/plugins`;
        for (const entry of readdirSync(pdir)) {
          try {
            // 终闸 Minor#2 修复：目录型 symlink（如 semantic-memory-tui → 外部源码目录）
            // 监视目标目录本身，文件型才 strip 到所在目录——否则源码编辑不可见
            const real = realpathSync(join(pdir, String(entry)));
            const st = statSync(real);
            addWatch(st.isDirectory() ? real : real.replace(/\/[^/]+$/, ""));
          } catch {
            /* 断链/瞬态条目：跳过 */
          }
        }
        addWatch(realpathSync(pdir)); // 真实文件形态的插件（如 memory.ts）落在本目录
      } catch {
        /* 无 plugins 目录：仅监视配置根 */
      }
    };
    scan();
    dbg(`watching: ${[...watchers.keys()].join(", ")}`);
    if (!watchers.size) {
      log("error", `no watchable dirs under ${root}; plugin inert`);
      return;
    }

    // ---- boot 恢复：原子认领名册（多进程唯一赢家），按 ts 升序向候选会话注入恢复文案 ----
    const resumeText =
      "⚠ OpenCode 服务已重启，此会话正在执行的任务被打断。请先核对现场再继续：" +
      "setsid 后台构建可能仍在运行——先查任务状态文件/BUILD_EXIT 再决定是否重跑；半成品产物需检查完整性。" +
      "若任务实际已完成或无需继续，向用户简要说明即可。";
    const resumeBoot = async () => {
      if (resumeOff) return;
      try {
        renameSync(rosterPath, claimPath); // 原子认领：覆盖旧 claim＝自然 GC
      } catch {
        return; // ENOENT＝无名册或已被他人认领，静默退出（并发 boot 唯一赢家）
      }
      let candidates = [];
      try {
        const claimed = JSON.parse(readFileSync(claimPath, "utf8"));
        // 坏档守卫与 rosterRead/seenRead 同款（数组形态拒收，终闸 B-F2）
        candidates = Object.entries(claimed && typeof claimed === "object" && !Array.isArray(claimed) ? claimed : {})
          .filter(([, v]) => v && typeof v === "object" && v.state !== "gone" && !writerAlive(v.pid))
          .map(([sid, v]) => ({ sid, ts: Number(v.ts) || 0 }))
          .sort((a, b) => a.ts - b.ts);
      } catch (e) {
        log("error", `resume claim parse failed: ${e?.message}`);
        return;
      }
      for (const c of candidates) {
        for (let attempt = 0; ; attempt++) {
          try {
            await ctx.session.prompt({ sessionID: c.sid, text: resumeText });
            break;
          } catch (e) {
            if (attempt >= 5) {
              // 1 首试＋5 重试用尽仍败：放弃该会话，仅记日志（恢复失败不抛）
              log("error", `resume ${c.sid} failed after ${attempt + 1} attempts: ${e?.message}`);
              break;
            }
            await new Promise((r) => {
              const t = setTimeout(r, resumeRetryMs);
              if (typeof t.unref === "function") t.unref();
            });
          }
        }
      }
    };
    void resumeBoot().catch((e) => log("error", `resume boot crashed: ${e?.message}`));

    // ---- 事件面：跟踪最近活跃会话（execution.succeeded；带退避重订阅）＋ 重启恢复记账 ----
    let lastSid = "";
    const controller = new AbortController();
    void (async () => {
      let backoffMs = 1_000;
      while (!controller.signal.aborted) {
        try {
          for await (const event of ctx.event.subscribe({ signal: controller.signal })) {
            backoffMs = 1_000;
            const id = event?.data?.sessionID;
            // 重启恢复记账（语义关键见头部设计段）：优雅关机 shutdown→resume（名册只做减法会被
            // 清空，必须移入 resume）；硬崩溃无事件、busy 留盘由 boot 认领——两种死法都覆盖；
            // user/inactivity/superseded＝用户本就想停，记 gone 永不复活。
            if (id) {
              if (event?.type === "session.execution.started") rosterWrite(id, "busy");
              else if (event?.type === "session.execution.interrupted")
                rosterWrite(id, event?.data?.reason === "shutdown" ? "resume" : "gone");
              else if (
                event?.type === "session.execution.succeeded" ||
                event?.type === "session.execution.failed" ||
                // session.idle 分支为防御性冗余：部分版本实测不发射（实证 .agent-experiences
                // /20261018-193346-95b8.md），终态已由 succeeded/failed/interrupted 覆盖；设计定稿按官方 OpenAPI 保留
                event?.type === "session.idle"
              )
                rosterWrite(id, "gone");
            }
            if (event?.type !== "session.execution.succeeded") continue;
            if (id) {
              const first = !lastSid;
              lastSid = id;
              // ocr#1：无会话期间留存的待播变更，首个会话就位即补排交付
              if (first && changed.size && !timer) schedule(debounceMs);
            }
          }
          if (controller.signal.aborted) return;
          log("error", `event loop ended; resubscribing in ${backoffMs}ms`);
        } catch (e) {
          if (controller.signal.aborted) return;
          log("error", `event loop crashed: ${e?.message}; resubscribing in ${backoffMs}ms`);
        }
        await new Promise((r) => setTimeout(r, backoffMs));
        backoffMs = Math.min(backoffMs * 2, 30_000);
      }
    })();

    // ---- 防抖 → 冷却 → 指纹去重 → 注入（批次留存至实际交付，防丢：ocr#1）----
    // 指纹去重（2026-10-24）：同一「文件集+mtime(秒粒度)」只播一次——多 opencode 进程（常驻 service＋
    // 各 headless run）各自实例化本插件，同一变更会各自投递（21 连发实证）；状态持久化于 XDG state。
    // 大幅抑制而非根除：先后触发形态已断链；同时发射竞态窗（check 与记账隔一次网络 prompt）仍可漏
    // （R2-A-F3/B-F4，尽力而为语义）。文件重写 → mtime 变 → 新指纹 → 照常播。
    const statePath = join(stateDir, "opencode-restart-nudge-seen.json");
    const seenRead = () => {
      try {
        const v = JSON.parse(readFileSync(statePath, "utf8"));
        return v && typeof v === "object" && !Array.isArray(v) ? v : {}; // 坏档形状（null/原始/数组）视同空（R2-B-F1/F2）
      } catch {
        return {};
      }
    };
    const seenWrite = (seen) => {
      try {
        const cutoff = Date.now() - 30 * 86_400_000;
        for (const k of Object.keys(seen)) {
          if (seen[k] < cutoff) delete seen[k]; // 30 天衰减，防无限增长
        }
        const tmp = `${statePath}.${process.pid}.tmp`;
        writeFileSync(tmp, JSON.stringify(seen));
        renameSync(tmp, statePath); // 原子换装（R2-B-F4：并发 writeFileSync 互截可产坏档）
      } catch {
        /* best-effort：写失败＝本轮去重失效，退回仅冷却语义 */
      }
    };
    const changed = new Set();
    let timer = null;
    let firing = false;
    let lastNudge = 0;
    const schedule = (delayMs) => {
      if (timer) clearTimeout(timer);
      timer = setTimeout(() => {
        timer = null;
        fire().catch((e) => log("error", `fire crashed: ${e?.message}`));
      }, delayMs);
      if (timer && typeof timer.unref === "function") timer.unref();
    };
    const note = (p) => {
      changed.add(p);
      schedule(debounceMs);
    };

    // 子会话上溯父会话（≤3 跳）：提醒给能执行重启的编排会话，不是干活的子代理
    const topSidOf = async (sid) => {
      let cur = sid;
      for (let i = 0; i < 3; i++) {
        try {
          const s = await ctx.session.get({ sessionID: cur });
          if (!s?.parentID) return cur;
          cur = s.parentID;
        } catch {
          return cur; // 会话记录不可得：就地使用，prompt 失败由调用方兜底
        }
      }
      return cur;
    };

    const fire = async () => {
      if (firing || !changed.size) return;
      firing = true;
      try {
        if (!lastSid) {
          dbg(`no active session; keep pending: ${[...changed].join(",")}`); // 留存：会话就位后补排
          return;
        }
        if (Date.now() - lastNudge < cooldownMs) {
          const wait = cooldownMs - (Date.now() - lastNudge);
          dbg(`cooldown suppress; re-arm in ${Math.round(wait / 1000)}s: ${[...changed].join(",")}`);
          schedule(wait); // 冷却到点自动重投，批次不丢
          return;
        }
        const files = [...changed];
        // 指纹去重：已播过的「文件集+mtime(秒粒度)」不再播（投递成功才记录——失败留存下次重投）。
        // 秒粒度＝utimesSync(Date ms 精度) 可复现同指纹，测试可判别；同秒内重写视为同一变更。
        let fp = "";
        try {
          fp = createHash("sha1")
            .update(
              files
                .map((p) => `${p}:${Math.floor(statSync(p).mtimeMs / 1000)}`)
                .sort()
                .join("|"),
            )
            .digest("hex")
            .slice(0, 16);
        } catch {
          fp = `p:${createHash("sha1").update(files.sort().join("|")).digest("hex").slice(0, 16)}`;
        }
        if (seenRead()[fp]) {
          dbg(`fingerprint dup, skip ${fp}: ${files.join(",")}`);
          for (const f of files) changed.delete(f);
          return;
        }
        const sid = await topSidOf(lastSid);
        const shown = files
          .slice(0, 5)
          .map((p) => p.split("/").pop())
          .join(", ");
        const more = files.length > 5 ? ` +${files.length - 5} more` : "";
        const text =
          `⚠ 检测到 OpenCode 配置/插件/MCP 变更（${shown}${more}）。这些变更须执行 ` +
          "`opencode service restart` 后才生效——TUI 重启不重载常驻 server，插件模块缓存持旧。" +
          "请向用户说明，并在用户方便时执行重启（重启前新插件/配置不生效）。" +
          "重启前本插件会自动检查各会话任务状态：若有任务在跑会暂缓重启并提示，待空闲或经用户明确同意（OPENCODE_RESTART_CONSENT=1）后再重启。";
        try {
          await ctx.session.prompt({ sessionID: sid, text });
          for (const f of files) changed.delete(f); // 只清已交付项：期间新到的变更留待下轮
          const seen = seenRead();
          seen[fp] = Date.now();
          seenWrite(seen);
          lastNudge = Date.now();
          dbg(`nudged ${sid}: ${files.join(",")}`);
        } catch (e) {
          log("error", `prompt ${sid} failed: ${e?.message}`); // 失败不清：批次留存待下次触发
        }
      } finally {
        firing = false;
      }
    };

    return () => {
      controller.abort();
      if (timer) clearTimeout(timer);
      for (const w of watchers.values()) {
        try {
          w.close();
        } catch {
          /* noop */
        }
      }
      watchers.clear();
    };
  },
};
