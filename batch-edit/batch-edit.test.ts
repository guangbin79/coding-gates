// batch-edit.test.ts — 冒烟测试（Req: BEDIT1）：注册/批量/原子/CRLF/折叠/越界/限额/序贯/守卫联动豁免。
// 运行：bun batch-edit/batch-edit.test.ts（自建临时 workspace，不触真实文件）
// Req: BEDIT1 门记录：<TMPDIR||/tmp>/opencode/req-gate/（ses_d68aa47f4ffeS3ZiZXcStUxGEf.md）
import { readFileSync, writeFileSync, mkdirSync, rmSync, existsSync, chmodSync, symlinkSync } from "node:fs";
import { join, dirname } from "node:path";

type Def = { name: string; execute: (input: unknown) => Promise<unknown> };
type HookEvent = {
  tool?: string;
  sessionID?: string;
  input?: Record<string, unknown>;
  result?: { content?: unknown } | string;
};

const HERE = dirname(new URL(import.meta.url).pathname);
const ROOT = join(HERE, ".batch-edit-test-root");
rmSync(ROOT, { recursive: true, force: true });
mkdirSync(ROOT, { recursive: true });

let pass = 0;
const fail: string[] = [];
const ok = (cond: unknown, name: string) => {
  if (cond) pass++;
  else fail.push(name);
};

// ---- 注册面（断言 1）----
const added: Def[] = [];
const fakeEditor = { add: (def: Def) => added.push(def) };
const plugin = await import("./batch-edit.ts");
await plugin.default.setup({
  tool: { transform: async (cb) => cb(fakeEditor) },
  location: { project: { directory: ROOT } },
});
const def = added.find((d) => d.name === "batch_edit") as Def; // 上一行 ok() 已断言注册成功
ok(!!def, "A1 注册 batch_edit");
ok(typeof def?.execute === "function", "A1b execute 可调");

// kill switch（断言 1b）
const before = added.length;
process.env.BATCH_EDIT_OFF = "1";
await plugin.default.setup({ tool: { transform: async (cb) => cb(fakeEditor) } });
ok(added.length === before, "A1c BATCH_EDIT_OFF=1 不注册");
delete process.env.BATCH_EDIT_OFF;

const run = async (edits: unknown) => ((await def.execute({ edits })) as { content: string }).content;
const mk = (rel: string, content: string) => {
  const abs = join(ROOT, rel);
  mkdirSync(dirname(abs), { recursive: true });
  writeFileSync(abs, content);
  return abs;
};
const rd = (rel: string) => readFileSync(join(ROOT, rel), "utf8");

// ---- 断言 2：多文件批量 ----
mk("a.ts", "one\ntwo\n");
mk("b.ts", "x=1\n");
mk("c.ts", "p\nq\n");
const r2 = await run([
  { path: "a.ts", oldString: "one", newString: "ONE" },
  { path: "a.ts", oldString: "two", newString: "TWO" },
  { path: "b.ts", oldString: "x=1", newString: "y=2" },
  { path: "c.ts", oldString: "q", newString: "Q" },
]);
ok(r2.startsWith("applied 4/4"), "A2 批量 applied 4/4");
ok(rd("a.ts") === "ONE\nTWO\n" && rd("b.ts") === "y=2\n" && rd("c.ts") === "p\nQ\n", "A2b 三文件内容精确");

// ---- 断言 3：二义拒改 + 原子零写入 ----
mk("d.ts", "dup\ndup\n");
mk("e.ts", "keep\n");
const r3 = await run([
  { path: "e.ts", oldString: "keep", newString: "changed" },
  { path: "d.ts", oldString: "dup", newString: "z" },
]);
ok(r3.startsWith("applied 0/2") && r3.includes("matched 2 times"), "A3 二义报错");
ok(rd("d.ts") === "dup\ndup\n" && rd("e.ts") === "keep\n", "A3b 原子零写入");

// ---- 断言 4：replaceAll ----
const r4 = await run([{ path: "d.ts", oldString: "dup", newString: "z", replaceAll: true }]);
ok(r4.startsWith("applied 1/1") && rd("d.ts") === "z\nz\n", "A4 replaceAll 全替换");

// ---- 断言 5：CRLF 保留 ----
mk("f.ts", "l1\r\nl2\r\n");
const r5 = await run([{ path: "f.ts", oldString: "l2", newString: "L2\nL2b" }]);
ok(r5.startsWith("applied 1/1") && rd("f.ts") === "l1\r\nL2\r\nL2b\r\n", "A5 CRLF 保留且 newString 随文件");

// ---- 断言 6：排版变体折叠 ----
mk("g.ts", "say \u2018hi\u2019 \u2014 ok\n");
const r6 = await run([{ path: "g.ts", oldString: "say 'hi' - ok", newString: "done" }]);
ok(r6.startsWith("applied 1/1") && rd("g.ts") === "done\n", "A6 排版变体折叠命中");

// ---- 断言 7：越界拒绝 ----
const evil = join(ROOT, "..", "evil.txt");
const r7 = await run([
  { path: "../evil.txt", oldString: "a", newString: "b" },
  { path: "e.ts", oldString: "keep", newString: "X" },
]);
ok(r7.startsWith("applied 0/2") && r7.includes("escapes workspace"), "A7 越界拒绝");
ok(!existsSync(evil) && rd("e.ts") === "keep\n", "A7b 未落盘");

// ---- 断言 8：限额 ----
const many = Array.from({ length: 101 }, (_, i) => ({ path: "a.ts", oldString: `n${i}`, newString: "m" }));
const r8 = await run(many);
ok(r8.includes("too many edits"), "A8 限额报错");

// ---- 断言 6b：混合行尾折叠（评审 F4：CRLF 强转不反噬原锚折叠）----
mk("f4.ts", "l1\r\nsay \u2018hi\u2019 \u2014 ok\nend\n");
const r6b = await run([{ path: "f4.ts", oldString: "say 'hi' - ok\nend", newString: "done" }]);
ok(r6b.startsWith("applied 1/1") && rd("f4.ts") === "l1\r\ndone\n", "A6b 混合行尾折叠命中");

// ---- 断言 7c：symlink 越界拒绝（评审 F2）----
writeFileSync(join(ROOT, "..", "outside-target.txt"), "orig\n");
mkdirSync(join(ROOT, "sub"), { recursive: true });
try {
  symlinkSync(join(ROOT, "..", "outside-target.txt"), join(ROOT, "sub", "link.ts"));
} catch {}
const r7c = await run([{ path: "sub/link.ts", oldString: "orig", newString: "hacked" }]);
ok(r7c.startsWith("applied 0/") && r7c.includes("outside workspace"), "A7c symlink 越界拒绝");
ok(readFileSync(join(ROOT, "..", "outside-target.txt"), "utf8") === "orig\n", "A7c2 外部文件未动");
rmSync(join(ROOT, "..", "outside-target.txt"), { force: true });
rmSync(join(ROOT, "sub"), { recursive: true, force: true });

// ---- 断言 3c：写阶段部分失败如实报（评审 F3）----
mk("w1.ts", "one\n");
mk("w2.ts", "two\n");
chmodSync(join(ROOT, "w2.ts"), 0o444);
const r3c = await run([
  { path: "w1.ts", oldString: "one", newString: "ONE" },
  { path: "w2.ts", oldString: "two", newString: "TWO" },
]);
ok(r3c.includes("write phase partial") && r3c.includes("1/2"), "A3c 写阶段部分失败如实报");
ok(rd("w1.ts") === "ONE\n" && rd("w2.ts") === "two\n", "A3c2 成功者已写失败者未动");
chmodSync(join(ROOT, "w2.ts"), 0o644);

// ---- 观测接口（Req: BEDIT1 二轮）：execute.after JSONL 审计 ----
process.env.XDG_STATE_HOME = join(HERE, "test-xdg");
mkdirSync(join(HERE, "test-xdg", "opencode", "batch-edit"), { recursive: true });
const hooks: Record<string, (e: HookEvent) => Promise<void>> = {};
await plugin.default.setup({
  tool: {
    transform: async (cb) => cb(fakeEditor),
    hook: (name, fn) => (hooks[name] = fn),
  },
});
ok(typeof hooks["execute.after"] === "function", "A13 观测 hook 注册");
const logPath = join(HERE, "test-xdg", "opencode", "batch-edit", "log.jsonl");
const lastLine = () => readFileSync(logPath, "utf8").trim().split("\n").pop() as string;
rmSync(logPath, { force: true }); // 幂等：清空累积行，断言恰一行
await hooks["execute.after"]({
  tool: "batch_edit",
  sessionID: "s-obs",
  input: { edits: [{ path: "/w/a.ts" }, { path: "/w/b\ud800.ts" }] }, // 孤代理字符 → fold
  result: { content: "applied 2/2" },
});
const lines = readFileSync(logPath, "utf8").trim().split("\n");
ok(lines.length === 1, "A13b 一行 JSONL");
const row = JSON.parse(lines[0]);
ok(row.edits === 2 && row.applied === 2 && row.sid === "s-obs", "A13c 字段正确");
ok(row.files[0] === "/w/a.ts" && row.files[1] === "/w/b?.ts", "A13d 路径 fold（孤代理→?）");
// A15 partial 写失败报文的计数解析（评审环 R1 F-1 修复回归）
await hooks["execute.after"]({
  tool: "batch_edit",
  sessionID: "s-obs-p",
  input: { edits: [{ path: "/w/a.ts" }, { path: "/w/b.ts" }] },
  result: { content: "error: write phase partial — 1/2 files written" },
});
const pRow = JSON.parse(lastLine());
ok(pRow.applied === 1 && pRow.appliedTotal === 2 && pRow.partial === true, "A15 partial 报文计数");
await hooks["execute.after"]({
  tool: "batch_edit",
  sessionID: "s-obs-x",
  input: {},
  result: { content: "unknown shape" },
});
const xRow = JSON.parse(lastLine());
ok(xRow.applied === null, "A15b 未解析报文记 null");
// A16 v2 真 shape：content 为块数组（[{type:"text",text:"..."}]），取首 text 块解析
await hooks["execute.after"]({
  tool: "batch_edit",
  sessionID: "s-obs-arr",
  input: { edits: [{ path: "/w/a.ts" }, { path: "/w/b.ts" }, { path: "/w/c.ts" }] },
  result: { content: [{ type: "text", text: "applied 3/3" }] },
});
const aRow = JSON.parse(lastLine());
ok(aRow.applied === 3 && aRow.appliedTotal === 3 && aRow.partial === false, "A16 数组形态解析");
// A17 reason 归桶（清单 B–G＋全桶；成功行 path:N 不误配为明细）
const cases = [
  ["applied 1/1\n[0] f.ts:12", "ok"],
  [
    "applied 0/1 (atomic: nothing written)\n[0] f.ts: oldString matched 3 times (add surrounding context or set replaceAll)",
    "ambiguous",
  ],
  ["applied 0/1 (atomic: nothing written)\n[0] f.ts: oldString not found", "not_found"],
  ["applied 0/1 (atomic: nothing written)\n[0] f.ts: file not found", "file_not_found"],
  ["applied 0/1 (atomic: nothing written)\n[0] f.ts: read failed (EACCES)", "read_failed"],
  ["applied 0/1 (atomic: nothing written)\n[0] f.ts: file exceeds 1000000 bytes", "too_large"],
  ["applied 0/1 (atomic: nothing written)\n[0] f.ts: resolves outside workspace via symlink", "symlink_escape"],
  ["applied 0/1 (atomic: nothing written)\n[0] f.ts: path escapes workspace", "escapes"],
  ["applied 0/1 (atomic: nothing written)\n[0] edit must be an object", "bad_shape"],
  ["applied 0/1 (atomic: nothing written)\n[0] missing path", "missing_path"],
  ["applied 0/1 (atomic: nothing written)\n[0] f.ts: novel failure mode", "other"],
  ["error: write phase partial — 1/2 files written\n/abs/w.ts: write failed (EACCES)", "write_partial"],
  ["error: edits must be a non-empty array", "empty_edits"],
  ["error: too many edits (101 > 100); split the batch", "too_many"],
  ["unknown shape", "unparsed"],
];
for (const [t, w] of cases) {
  await hooks["execute.after"]({ tool: "batch_edit", sessionID: "s17", input: {}, result: { content: t } });
  ok(JSON.parse(lastLine()).reason === w, `A17 ${w}`);
}
// R1 回归（B 册 F1）：明细行内嵌换行 path 以输入真值折单行，归桶不串
await hooks["execute.after"]({
  tool: "batch_edit",
  sessionID: "s17",
  input: { edits: [{ path: "a\nb" }] },
  result: { content: "applied 0/1 (atomic: nothing written)\n[0] a\nb: file not found" },
});
ok(JSON.parse(lastLine()).reason === "file_not_found", "A17 多行 path 折单行");
// LOG_OFF 只停观测不停工具
process.env.BATCH_EDIT_LOG_OFF = "1";
const hooks2: Record<string, (e: HookEvent) => Promise<void>> = {};
let added2 = 0;
await plugin.default.setup({
  tool: {
    transform: async (cb) => cb({ add: () => added2++ }),
    hook: (name, fn) => (hooks2[name] = fn),
  },
});
delete process.env.BATCH_EDIT_LOG_OFF;
ok(Object.keys(hooks2).length === 0 && added2 === 1, "A14 LOG_OFF 只停观测不停工具");

// ---- 断言 9：同文件序贯（后条锚由前条产出）----
mk("h.ts", "v1\n");
const r9 = await run([
  { path: "h.ts", oldString: "v1", newString: "v2" },
  { path: "h.ts", oldString: "v2", newString: "v3" },
]);
ok(r9.startsWith("applied 2/2") && rd("h.ts") === "v3\n", "A9 序贯应用");

// ---- workspace 内绝对路径 ----
mk("abs.ts", "abs\n");
const rj = await run([{ path: join(ROOT, "abs.ts"), oldString: "abs", newString: "ABS" }]);
ok(rj.startsWith("applied 1/1") && rd("abs.ts") === "ABS\n", "AJ 绝对路径");

// ---- 断言 12：BUILTIN-ONLY ----
const src = readFileSync(join(HERE, "batch-edit.ts"), "utf8");
const bareImports = src
  .split("\n")
  .filter((l) => /^import /.test(l))
  .filter((l) => !l.includes("node:"));
ok(bareImports.length === 0, "A12 仅 node:* 导入");

rmSync(ROOT, { recursive: true, force: true });
rmSync(join(HERE, "test-xdg"), { recursive: true, force: true });
console.log(`${pass} passed, ${fail.length} failed`);
if (fail.length) {
  console.log("FAILED:", ...fail);
  process.exit(1);
}
