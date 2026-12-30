// codemode-probe.ts — 活体探针（ag-6b347c81-e2a9d1 交付物 1）：记录 execute.after 原始
// 事件形状，定位 Code Mode（opencode execute 沙箱）内层工具调用在事件面上的可见性——
// 事故 ag-6b34605c：内层 tools.batch_edit 改文件不产生 edit/write/batch_edit 工具名事件，
// 评审环 editPaths 不记账 → 误归 residue(report-only)。
// 活体形态硬性要求（任务书）：tmux 驱动 opencode --standalone 独立实例＋实例内真跑一次
// Code Mode 内层 tools.batch_edit 写；裸 bun＋mock ctx 无效。
// 双模式：
//   opencode 作为插件加载（import.meta.main=false）→ 只注册探针钩子＋总线订阅；
//   bun 直接运行（import.meta.main=true）→ 驱动沙箱 config＋tmux standalone 实例＋发送
//   Code Mode 提示词＋等待探针日志落证。
// 用法: bun review-loop/e2e/codemode-probe.ts   （产物 /tmp/opencode/codemode-probe-*/probe.log）
// 取证出处（opencode.db，前次运行确认）：part state.metadata.toolCalls =
//   [{tool:"batch_edit", status:"completed", input:{edits:[{path,oldString,newString},…]}}…]
import {
  appendFileSync,
  copyFileSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { execFileSync } from "node:child_process";
import { join } from "node:path";

const probeLog = () => process.env.CODEMODE_PROBE_LOG ?? "/tmp/opencode/codemode-probe.log";
const clip = (v, n = 600) => {
  let s = "";
  try {
    s = typeof v === "string" ? v : (JSON.stringify(v) ?? String(v));
  } catch {
    s = String(v);
  }
  return typeof s === "string" && s.length > n ? `${s.slice(0, n)}…(+${s.length - n})` : s;
};
const log = (tag, obj) => {
  try {
    // 不做对象级截断（终闸 ocr F10）：各字段已按自身预算 clip，外层 600 帽会把
    // a0_metadata/a1_metadata（4000/8000）整体吃掉——toolCalls 证据永不到盘。
    appendFileSync(probeLog(), `${new Date().toISOString()} ${tag} ${JSON.stringify(obj)}\n`);
  } catch {
    /* probe logging is best-effort */
  }
};

export default {
  id: "codemode-probe",
  setup(ctx) {
    // 全量钩子原始形状：argc＋两参数各自的键与载荷（截断）——运行时形状漂移（2.0.32 单参
    // event vs 2.6.7 类型 (input,output)）由实测裁决，不做假设。
    ctx.tool.hook("execute.after", (...args) => {
      log("hook", {
        argc: args.length,
        a0_keys: args[0] && typeof args[0] === "object" ? Object.keys(args[0]) : String(args[0]),
        a0_tool: args[0]?.tool,
        a0_sessionID: args[0]?.sessionID,
        a0_input: clip(args[0]?.input, 300),
        a0_args: clip(args[0]?.args, 300),
        a0_result: clip(args[0]?.result, 200),
        a0_metadata: clip(args[0]?.metadata, 4000),
        a1_keys: args.length > 1 && args[1] && typeof args[1] === "object" ? Object.keys(args[1]) : undefined,
        a1_title: clip(args[1]?.title, 200),
        a1_output: clip(args[1]?.output, 200),
        a1_metadata: clip(args[1]?.metadata, 8000),
      });
    });
    // 总线旁听：若钩子面探不到内层调用，查 message part 更新事件是否携带 toolCalls。
    void (async () => {
      try {
        for await (const event of ctx.event.subscribe({})) {
          const t = String(event?.type ?? "");
          if (!/part|tool/i.test(t)) continue;
          log("bus", { type: t, keys: Object.keys(event ?? {}), data: clip(event?.data ?? event, 3000) });
        }
      } catch (e) {
        log("bus-error", String(e?.message ?? e));
      }
    })();
  },
};

// ---- 驱动器（bun 直跑）：沙箱 config＋tmux standalone＋Code Mode 内层 batch_edit 真写 ----
if (import.meta.main) {
  mkdirSync("/tmp/opencode", { recursive: true }); // 父目录守卫（终闸 B3）：无该目录环境下 mkdtempSync 裸 ENOENT 绕过 die() 诊断路径
  const TMP = mkdtempSync("/tmp/opencode/codemode-probe-");
  const REPO = join(TMP, "repo");
  const CFGROOT = join(TMP, "cfg");
  const RLCFG = join(CFGROOT, "opencode");
  const PROBE_LOG = join(TMP, "probe.log");
  process.env.CODEMODE_PROBE_LOG = PROBE_LOG;
  const die = (msg) => {
    console.error(`codemode-probe: ${msg}`);
    console.error(`  tmp=${TMP} log=${PROBE_LOG}`);
    try {
      execFileSync("tmux", ["kill-session", "-t", "cmprobe"], { stdio: "ignore" });
    } catch {
      /* 会话可能尚不存在（启动前失败路径），幂等清理 */
    }
    process.exit(1);
  };
  // 沙箱仓：两个目标文件预置锚文本（batch_edit 双 edits——验证 N 条路径可见性）
  execFileSync("bash", [
    "-c",
    `mkdir -p "$1" && cd "$1" && git init -q . && git config user.email probe@t && git config user.name probe && printf '.omo/\\n.review-loop/\\n' >.gitignore && printf 'anchor one\\n' >probe-edit.txt && printf 'anchor two\\n' >probe-two.txt && git add -A && git commit -qm init`,
    "sh",
    REPO,
  ]);
  // 沙箱 config（照 e2e S 场景惯用法：全局 opencode.json 剥 mcp+plugins，保 model/providers/agents/permissions；
  // package.json 必须在场——v2.2.6+ TUI 启动路径下缺它 provider baseURL 不生效→401）
  mkdirSync(join(RLCFG, "plugins"), { recursive: true });
  const srcCfg = process.env.RL_PROBE_SRC_CFG ?? `${process.env.HOME}/.config/opencode`;
  // batch_edit 系本地插件工具（plugins/batch-edit.ts）非核心——Code Mode 目录无内置
  // edit/write（batch-edit.ts 头注 2026-12-21 实证：execute 内调不到直连工具），内层可用
  // 写工具即 batch_edit；探针沙箱必须挂载它，实例内才真跑得出内层 tools.batch_edit 写
  //（首轮探针实测：裸沙箱 Code Mode 无 batch_edit，agent 转而 question 问询卡死）。
  // 缺席即 preflight 快败（终闸 ocr F8）：否则烧满 300s 落无诊断 TIMEOUT。
  const batchEditSrc = join(srcCfg, "plugins/batch-edit.ts");
  if (!existsSync(batchEditSrc)) die(`沙箱前置缺失: ${batchEditSrc}（内层 tools.batch_edit 无载体，必空转）`);
  try {
    const c = JSON.parse(readFileSync(join(srcCfg, "opencode.json"), "utf-8"));
    delete c.mcp;
    delete c.plugins;
    writeFileSync(join(RLCFG, "opencode.json"), JSON.stringify(c));
  } catch (e) {
    die(`沙箱 config 生成失败: ${e?.message}`);
  }
  writeFileSync(join(RLCFG, "package.json"), '{"name":"codemode-probe-sandbox","private":true}');
  if (existsSync(join(srcCfg, "node_modules")))
    execFileSync("ln", ["-sfn", join(srcCfg, "node_modules"), join(RLCFG, "node_modules")]);
  execFileSync("ln", [
    "-sfn",
    // 自定位用 import.meta.path（终闸 ocr F4）：cwd 相对拼路径只在仓根可跑，他目录运行
    // 时 symlink 悬空＝插件不载＝白烧 300s 落 "(no log)"。
    import.meta.path,
    join(RLCFG, "plugins/codemode-probe.ts"),
  ]);
  // batch_edit 系本地插件工具（plugins/batch-edit.ts）非核心——Code Mode 目录无内置
  // edit/write（batch-edit.ts 头注 2026-12-21 实证：execute 内调不到直连工具），内层可用
  // 写工具即 batch_edit；探针沙箱必须挂载它，实例内才真跑得出内层 tools.batch_edit 写
  //（首轮探针实测：裸沙箱 Code Mode 无 batch_edit，agent 转而 question 问询卡死）。
  execFileSync("ln", ["-sfn", batchEditSrc, join(RLCFG, "plugins/batch-edit.ts")]);
  // 中断清理（终闸 B4）：驱动器被杀（评审 harness 超时/Ctrl-C）时 detached tmux 会话与
  // TMP 不随进程退——信号处理器就地回收（下次运行旧会话 kill 自愈为兜底）。
  const signalCleanup = () => {
    try {
      execFileSync("tmux", ["kill-session", "-t", "cmprobe"], { stdio: "ignore" });
    } catch {
      /* 会话可能已被并发清理，幂等回收 */
    }
    process.exit(143);
  };
  process.on("SIGTERM", signalCleanup);
  process.on("SIGINT", signalCleanup);
  // standalone 实例（私有 server＝独立 env＋新载插件代码，不依赖常驻 service）
  try {
    execFileSync("tmux", ["kill-session", "-t", "cmprobe"], { stdio: "ignore" });
  } catch {
    /* 上一轮残留会话可能不存在，幂等 */
  }
  execFileSync("tmux", [
    "new-session",
    "-d",
    "-s",
    "cmprobe",
    "-x",
    "220",
    "-y",
    "50",
    `cd ${REPO} && MEMORY_PLUGIN_AUTOSTART=0 CODEMODE_PROBE_LOG=${PROBE_LOG} XDG_CONFIG_HOME=${CFGROOT} opencode --standalone`,
  ]);
  console.log(`codemode-probe: instance booting (tmp=${TMP})`);
  execFileSync("sleep", ["15"]);
  const send = (msg) => {
    execFileSync("tmux", ["send-keys", "-t", "cmprobe", "-l", msg]);
    execFileSync("sleep", ["1"]);
    execFileSync("tmux", ["send-keys", "-t", "cmprobe", "Enter"]);
  };
  send(
    "使用 execute 工具（Code Mode）运行一段代码完成文件修改：await tools.batch_edit({ edits: [ { path: 'probe-edit.txt', oldString: 'anchor one', newString: 'edited one' }, { path: 'probe-two.txt', oldString: 'anchor two', newString: 'edited two' } ] })。禁止用 edit/write/bash 改文件，只准 execute 内层 tools.batch_edit。完成后回复 ok。",
  );
  console.log("codemode-probe: prompt sent, waiting for inner batch_edit evidence…");
  let ok = false;
  for (let i = 0; i < 60; i++) {
    try {
      const body = readFileSync(PROBE_LOG, "utf-8");
      // 判据机器钉死 result.output.toolCalls 嵌套（终闸 ocr F5）：仅 a0_tool=execute＋batch_edit
      // 会被 input.code 文本本身（含 "tools.batch_edit"）满足——必须同行出现 toolCalls 字样
      //（input.code 不含该词）才证明嵌套键实测在场，与 DB state.metadata.toolCalls 取证对齐。
      if (
        body
          .split("\n")
          .some((l) => l.includes('"a0_tool":"execute"') && l.includes("toolCalls") && l.includes("batch_edit"))
      ) {
        ok = true;
        break;
      }
    } catch {
      /* log 未建（实例启动中）属预期 ENOENT；其余错误由超时路径统一暴露 */
    }
    execFileSync("sleep", ["5"]);
  }
  try {
    execFileSync("tmux", ["kill-session", "-t", "cmprobe"], { stdio: "ignore" });
  } catch {
    /* 会话可能已被模型回合结束/早退清理，幂等 */
  }
  const body = existsSync(PROBE_LOG) ? readFileSync(PROBE_LOG, "utf-8") : "(no log)";
  console.log(`codemode-probe: ${ok ? "EVIDENCE CAPTURED" : "TIMEOUT — dumping raw log"}`);
  console.log(body.split("\n").slice(-40).join("\n"));
  if (!ok) die("内层 batch_edit 证据未捕获（300s）");
  console.log(`codemode-probe: PASS — log at ${PROBE_LOG}`);
  // 取证产物持久化（终闸 A-S1）：成功路径不删证据——固定路径副本供证据链复查（TMP 仍清）。
  try {
    copyFileSync(PROBE_LOG, "/tmp/opencode/codemode-probe-last.log");
    console.log("codemode-probe: evidence copy at /tmp/opencode/codemode-probe-last.log");
  } catch {}
  rmSync(TMP, { recursive: true, force: true });
}
