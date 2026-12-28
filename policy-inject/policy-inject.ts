// policy-inject.ts — OpenCode V2 plugin: 会话启动注入全局软策略（policy.md 正文）。
// 承接 AGENTS.md「检索策略」句撤除前的全局软面辐射（第 20 安装目标）；策略随仓演进，
// 工具真源与欠账台账见 docs/agents/knowledge/modules/toolchain.md。
//
// 先例选线（仓内调查）：memory 插件 stable 线 session.hook("context") 会话上下文
// 构建时注入 event.system——本插件单钩子最小面同款；工件自定位沿 review-loop-trigger
// （realpathSync 派生——symlink 部署解回仓内真身，策略正文永远跟仓走）。每次注入读
// policy.md（读时读证，编辑仓文件免重装即时生效，ocr-lint-rules 同款纪律）；每会话
// 注入一次（sessionID 去重）；正文加「[policy] 」前缀。
//
// payload drift / 读失败静默跳过（fail-open，禁掀翻 server）。
// Kill switch: POLICY_INJECT_OFF=1 → setup 注册零 hook（全兄弟同款豁免纪律）。

import { readFileSync, realpathSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

export default {
  id: "policy-inject",
  async setup(ctx: {
    session: {
      hook(
        kind: string,
        fn: (event: { sessionID?: string; system?: Array<{ type: string; text: string }> }) => Promise<void>,
      ): unknown;
    };
  }) {
    if (process.env.POLICY_INJECT_OFF === "1") return; // 零 hook 注册
    if (typeof ctx?.session?.hook !== "function") return; // 未知 ctx 形态（legacy 线）fail-open 不注册
    // 工件自定位：插件 realpath 兄弟 policy.md（review-loop-trigger 同款）
    const policyPath = join(dirname(realpathSync(fileURLToPath(import.meta.url))), "policy.md");
    const seen = new Set<string>(); // 已注入会话 sid——每会话一次
    await ctx.session.hook(
      "context",
      async (event: { sessionID?: string; system?: Array<{ type: string; text: string }> }) => {
        try {
          const sid = event?.sessionID;
          if (typeof sid !== "string" || seen.has(sid)) return;
          seen.add(sid);
          const body = readFileSync(policyPath, "utf8").trim(); // 读时读证：免重装即时生效
          if (body && Array.isArray(event?.system)) {
            event.system.push({ type: "text", text: `[policy] ${body}` });
          }
        } catch {
          // fail-open：读失败/payload drift 静默跳过，禁掀翻 server
        }
      },
    );
  },
};
