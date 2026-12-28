// upgrade-sentinel.ts — OpenCode V2 插件：opencode 升级哨兵（纯提醒非拦截）。
// 指纹（tests/upgrade-regression.sh 全绿才写、红不更新）vs `opencode --version` 不一致→每会话
// 一次性提醒跑聚合回归（含脚本路径；模块级去重防刷屏）。静默面（fail-open 家规）：
// 一致／无指纹（首次只由脚本建立，插件不写）／opencode 不可达／异常——一律静默。
// 测试缝：UPGRADE_SENTINEL_HOME（指纹目录，selftest 用隔离路径）；UPGRADE_SENTINEL_OFF=1 惰性。
import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { spawnSync } from "node:child_process";

const fingerprintPath = () =>
  join(
    process.env.UPGRADE_SENTINEL_HOME || join(homedir(), ".local/share/opencode/upgrade-sentinel"),
    "last-ok-version",
  );
const currentVersion = () => {
  try {
    const r = spawnSync("opencode", ["--version"], { encoding: "utf8", timeout: 5000 });
    const ver = String(r.stdout || "")
      .trim()
      .split("\n")[0]
      .trim();
    return r.error || r.status !== 0 || !ver ? "" : ver;
  } catch {
    return "";
  } // opencode 不可达：fail-open 静默
};
const reminded = new Set<string>(); // 模块级：同进程内每会话只提醒一次（防刷屏）
type Ctx = {
  event: { subscribe(o: { signal: AbortSignal }): AsyncIterable<{ data?: { sessionID?: string } }> };
  session: { prompt(i: { sessionID: string; text: string }): Promise<unknown> };
};
export default {
  id: "upgrade-sentinel",
  setup(ctx: Ctx) {
    if (process.env.UPGRADE_SENTINEL_OFF === "1") return;
    const ver = currentVersion();
    if (!ver) return;
    let ok = "";
    try {
      ok = readFileSync(fingerprintPath(), "utf8").trim();
    } catch {
      return; // 无指纹（首次）：静默，指纹只由回归脚本建立
    }
    if (ok === ver) return; // 一致：静默
    const text =
      `⚠ opencode 当前版本 ${ver} 与最近回归通过的版本 ${ok} 不一致——升级是兼容性事件` +
      "（历史判例：守卫静默失效）。请在方便时运行聚合回归验证守卫兼容性，全绿后指纹自动更新：" +
      "`bash tests/upgrade-regression.sh`（coding-gates 仓）。纯提醒非拦截。";
    const controller = new AbortController();
    void (async () => {
      for await (const event of ctx.event.subscribe({ signal: controller.signal })) {
        const sid = event?.data?.sessionID;
        if (!sid || reminded.has(sid)) continue;
        reminded.add(sid); // 先记账再投递：投递失败也不重试（防骚扰，fail-open）
        try {
          await ctx.session.prompt({ sessionID: sid, text });
        } catch {
          /* 纯提醒：投递失败静默 */
        }
      }
    })().catch(() => {}); // 订阅/prompt 循环自身崩溃：纯提醒面 fail-open 静默
    return () => controller.abort(); // 热重载换装：宿主调 cleanup 断开旧订阅（config-restart-nudge 同款，防订阅累积）
  },
};
