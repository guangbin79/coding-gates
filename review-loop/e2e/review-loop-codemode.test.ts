// review-loop-codemode.test.ts — Code Mode 内层写观测＋batch_edit 全量路径记账（ag-6b347c81）：
// a. execute 外层事件携带 result.output.toolCalls 内层 batch_edit → editPaths 全量记账 →
//    scope 归 session-edited（ag-6b34605c 事故修复：内层写不再误归 residue）；
// b. 无事件外来改动（bash 直写）→ 仍 residue(review-only)（防放宽回归，2026-10-08 红线）；
// c. 经 Code Mode 途径写 .review-loop/、.omo 路径 → isOmoPath 守卫不被绕（R1 不回归）；
// d. 直连 batch_edit 多文件 → N 条路径全量入账（Req: BEDIT1 扩语义回归锚）＋内层
//    status!=completed 不计（失败写≠产品编辑）。
// fixture 出处（取证/probe 实测摘录，非虚构形状）：
//  - 内层调用形状：opencode.db session_part state.metadata.toolCalls（ag-6b34605c 会话取证）
//    ＝ [{tool:"batch_edit", status:"completed", input:{edits:[{path,oldString,newString},…]}}…]；
//  - 外层事件形状：review-loop/e2e/codemode-probe.ts 活体实测（opencode v2.6.7，tmux
//    --standalone 独立实例＋实例内真实内层 tools.batch_edit 写）＝单参 event
//    {tool:"execute",sessionID,agent,messageID,id,input:{code},status,
//     result:{output:{output,toolCalls:[…],files:[]},content:[…]}}；本测试按该形状注入钩子。
// 运行：cd 仓根 && bun review-loop/e2e/review-loop-codemode.test.ts（自建临时 git 仓，不触真实配置）
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { setTimeout as sleep } from "node:timers/promises";
import assert from "node:assert";

mkdirSync("/tmp/opencode", { recursive: true });
const root = mkdtempSync("/tmp/opencode/rlcm-test-");
execFileSync("git", ["init", "-q", root]);
process.env.REVIEW_LOOP_COOLDOWN_S = "0";
process.env.REVIEW_LOOP_IDLE_MIN_S = "0";
process.env.REVIEW_LOOP_DEBUG = "1";
delete process.env.REVIEW_LOOP_OFF;
const origCwd = process.cwd();
process.chdir(root); // ensureHooks 只触临时仓；钩内 resolve() 按 cwd 解析相对路径＝夹具同款

let pushEvent = () => {};
const hookFns = new Map();
const prompts = [];
const { default: plugin } = await import("../review-loop-trigger.ts");
const cleanup = plugin.setup({
  session: {
    get: async () => ({ parentID: null, location: { directory: root } }),
    switchAgent: async () => ({}),
    prompt: async (p) => {
      prompts.push(p);
      return {};
    },
    context: async () => [],
  },
  event: {
    subscribe: async function* () {
      while (true) yield await new Promise((r) => (pushEvent = r));
    },
  },
  tool: {
    hook: (name, fn) => hookFns.set(name, fn),
  },
});

// execute 外层事件 fixture（探针实测形状，见文件头出处）——内层 toolCalls 由用例注入
const executeEvent = (sid, toolCalls) => ({
  tool: "execute",
  sessionID: sid,
  agent: "build",
  messageID: "msg_fixture",
  id: "call_fixture",
  input: { code: "// codemode fixture" },
  status: "completed",
  result: { output: { output: "ok", toolCalls, files: [] }, content: [{ type: "text", text: "ok" }] },
});
const waitFor = async (cond, ms = 15_000) => {
  const deadline = Date.now() + ms;
  while (!cond()) {
    if (Date.now() > deadline) return false;
    await sleep(50);
  }
  return true;
};
const complete = async (sid) => {
  pushEvent({ type: "session.execution.succeeded", data: { sessionID: sid } });
  await waitFor(() => dbgLog().includes(`id=${sid}`));
};
const auditPath = join(root, ".review-loop/session-edits.json");
const dbgLog = () => {
  try {
    return readFileSync(join(root, ".review-loop/plugin-debug.log"), "utf-8");
  } catch {
    return "";
  }
};

await sleep(100); // 事件泵就位

try {
  // a. 内层 batch_edit 双路径 → 全量记账 → scope 归 session-edited（事故修复主断言）。
  //    夹具：先落盘（existsSync 守卫），再发外层 execute 事件（result.output.toolCalls 携带
  //    内层调用，DB 取证形状）；首条路径取仓相对形（夹具 cwd=根，过 resolve 归一分支）。
  const sidA = "ses_aaaaaaaa1";
  writeFileSync(join(root, "cm-a.ts"), "cm-a new");
  writeFileSync(join(root, "cm-b.ts"), "cm-b new");
  hookFns.get("execute.after")(
    executeEvent(sidA, [
      {
        tool: "batch_edit",
        status: "completed",
        input: {
          edits: [
            { path: "cm-a.ts", oldString: "cm-a old", newString: "cm-a new" },
            { path: join(root, "cm-b.ts"), oldString: "cm-b old", newString: "cm-b new" },
          ],
        },
      },
    ]),
  );
  await complete(sidA);
  await waitFor(() => prompts.length >= 1);
  assert.match(
    prompts[0].text,
    /session-edited: cm-a\.ts,cm-b\.ts/,
    "inner batch_edit both paths must be session-edited",
  );
  assert.ok(!prompts[0].text.includes("residue(review-only):"), "no foreign edits here — no residue segment");
  let audit = JSON.parse(readFileSync(auditPath, "utf-8"));
  assert.strictEqual(audit.sessionID, sidA);
  assert.deepStrictEqual(audit.edited, [join(root, "cm-a.ts"), join(root, "cm-b.ts")], "audit lists both inner paths");
  // 夹具清认领：案例 a 注入留下的仓级 scope-claim（TTL 40min）会以 claim-skip 拦截后续案例
  // 的注入（真实语义＝TTL 过期接管）；测试无 TTL 等待，逐案例移除模拟接管。
  rmSync(join(root, ".review-loop/.scope-claim.json"), { force: true });

  // b. 无事件外来改动仍 residue（红线）：同会话内层写自己文件＋bash 直写外来文件（不经任何
  //    工具事件）→ scope 必须同时含 session-edited 与 residue(review-only)，二分不被放宽。
  const sidB = "ses_bbbbbbbb2";
  writeFileSync(join(root, "leftover-b.ts"), "foreign\n"); // bash 直写：零事件
  writeFileSync(join(root, "cm-own.ts"), "own new");
  hookFns.get("execute.after")(
    executeEvent(sidB, [
      {
        tool: "batch_edit",
        status: "completed",
        input: { edits: [{ path: join(root, "cm-own.ts"), oldString: "own old", newString: "own new" }] },
      },
    ]),
  );
  await complete(sidB);
  await waitFor(() => prompts.length >= 2);
  assert.match(prompts[1].text, /session-edited: cm-own\.ts/, "own inner edit stays session-edited");
  assert.match(
    prompts[1].text,
    /residue\(review-only\): .*leftover-b\.ts/,
    "bash-written foreign file must stay residue",
    // 前案例残留脏文件（cm-a/cm-b，sidA 所写）对 sidB 同为外来 → 同段 residue 属正确二分；
    // 本断言锚定 bash 直写文件落在 residue 段（红线：无事件改动不得翻成 session-edited）。
  );
  rmSync(join(root, ".review-loop/.scope-claim.json"), { force: true }); // 同上：案例 b 注入认领清位

  // c. 经 Code Mode 途径写 .review-loop/、.omo 路径不计产品编辑（R1 守卫不被绕，含文件存在
  //    时——排除靠 isOmoPath 而非 existsSync 失败）。
  const sidC = "ses_cccccccc3";
  mkdirSync(join(root, ".review-loop/notes"), { recursive: true });
  mkdirSync(join(root, ".omo/plan"), { recursive: true });
  writeFileSync(join(root, ".review-loop/notes/cm.md"), "artifact\n");
  writeFileSync(join(root, ".omo/plan/cm.md"), "artifact\n");
  hookFns.get("execute.after")(
    executeEvent(sidC, [
      {
        tool: "batch_edit",
        status: "completed",
        input: {
          edits: [
            { path: join(root, ".review-loop/notes/cm.md"), oldString: "artifact", newString: "revised" },
            { path: join(root, ".omo/plan/cm.md"), oldString: "artifact", newString: "revised" },
          ],
        },
      },
    ]),
  );
  await complete(sidC);
  await waitFor(() => dbgLog().includes("gate=edits BLOCK id=ses_cccccccc3"), 5000);
  assert.match(dbgLog(), /gate=edits BLOCK id=ses_cccccccc3/, "omo/review-loop inner writes must not create debt");
  assert.ok(!dbgLog().includes(`id=ses_cccccccc3 — injecting`), "no injection for artifact-only session");

  // d. 直连 batch_edit 多文件 N 条全量入账（BEDIT1 扩语义回归锚）＋内层 status!=completed
  //    不计（失败写≠产品编辑）。d4 预提交成净文件：失败内层调用若被误记账会进 audit
  //    （audit＝editPaths 记账真相，与树态/归属无关）；净文件又保证 scope 文本零 d4 噪声。
  //    d5＝终闸 B1/C1 回归锚：batch_edit fail-open——零写入失败批次以「applied 0/N」正常
  //    返回、status 恒 completed、文件在场（外来脏文件形态），仅 existsSync 必误拔成
  //    session-edited（越红线方向）；内容锚验证（newString 不在场）必须排除它。
  const sidD = "ses_dddddddd4";
  for (const n of ["d1.ts", "d2.ts", "d3.ts", "d4.ts"]) writeFileSync(join(root, n), `${n} new`);
  writeFileSync(join(root, "d5-foreign.ts"), "foreign content untouched\n"); // 零写入失败目标（外来脏文件形态）
  execFileSync("git", ["-C", root, "-c", "user.email=d@d", "-c", "user.name=d", "add", "d4.ts"]);
  execFileSync("git", ["-C", root, "-c", "user.email=d@d", "-c", "user.name=d", "commit", "-qm", "d4 clean"]);
  hookFns.get("execute.after")({
    tool: "batch_edit",
    sessionID: sidD,
    input: {
      edits: [
        { path: join(root, "d1.ts"), oldString: "d1.ts old", newString: "d1.ts new" },
        { path: join(root, "d2.ts"), oldString: "d2.ts old", newString: "d2.ts new" },
        { path: join(root, "d3.ts"), oldString: "d3.ts old", newString: "d3.ts new" },
        // 真实失败批次形状：status=completed＋oldString 与文件内容不符→零写入
        { path: join(root, "d5-foreign.ts"), oldString: "no such anchor", newString: "never written" },
      ],
    },
  });
  hookFns.get("execute.after")(
    executeEvent(sidD, [
      {
        tool: "batch_edit",
        status: "error",
        input: { edits: [{ path: join(root, "d4.ts"), oldString: "x", newString: "y" }] },
      },
      {
        tool: "agora.message_post",
        status: "completed",
        input: { kind: "note", body: "non-write tool must be ignored" },
      },
    ]),
  );
  await complete(sidD);
  await waitFor(() => prompts.length >= 3);
  assert.match(prompts[2].text, /session-edited: d1\.ts,d2\.ts,d3\.ts/, "direct batch_edit must account ALL N paths");
  assert.match(
    prompts[2].text,
    /residue\(review-only\): .*d5-foreign\.ts/,
    "zero-write failed batch entry (completed status, foreign dirty file) must stay residue",
  );
  audit = JSON.parse(readFileSync(auditPath, "utf-8"));
  assert.deepStrictEqual(
    audit.edited,
    [join(root, "d1.ts"), join(root, "d2.ts"), join(root, "d3.ts")],
    "audit lists exactly the three written paths; failed-status d4 and zero-write d5 must not be accounted",
  );
} finally {
  try {
    cleanup?.();
  } catch {
    /* noop */
  }
  process.chdir(origCwd);
  rmSync(root, { recursive: true, force: true });
}
console.log("review-loop codemode observation: PASS");
