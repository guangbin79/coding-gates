// gy-worktree-strategy.ts — opencode worktree strategy 插件（T3，2026-12-24）：把 worktree_create
// 的命名落位收进家规组件——create 决策梯铸家规公式名（WT_NAME_RE 同源语义，准源 git-guard.ts）、
// 落位 toplevel 父目录、jsonl 入册交 git-guard janitor 代清。
// 注册（T3 可行性报告探针实证）：setup 内 ctx.worktree.transform(editor => editor.add(definition))，
// 最后注册者成默认；definition={id,create({sourceDirectory,directory,branch?})→{directory},
// remove({directory,force}),list(sourceDirectory)→{directory,type}[]}。create 收 core 拼好的
// 建议路径（tool 仅 name 入参，{TYPE,BRIEF} 经 name 编码携带）返实际路径（可不同须存在）；
// strategy 走 server 内部 git 不经 bash——bash 面守卫天然不涉，janitor 入册唯一通道＝jsonl（F6）。
// 决策梯（goal spec 1）：①name 含 __wt-→按公式用，缺 4hex 随机后缀自动补 ②单 dash 编码
// TYPE-BRIEF→<toplevel名>__wt-<TYPE>-<BRIEF>__<MMDDHHMM>-<4hex> ③其余→OperationError。
// 落位（goal spec 3）：strategy 自算 toplevel 父目录，不依赖 worktree.directory config——该
// config（opencode.json "worktree":{"directory":".."}，64ae364 部署）只供 core 拼建议路径，
// strategy 拥有最终落位（两层关系，防后人误配本插件为「跟随 config」）。
// remove 幂等（F4 裁决）：自有已删＝no-op＋registry tombstone；非自有＝OperationError；未带
// force 失败→OperationError 请求 force 重试（无 git 回退）。
// 入册（goal spec 5）：create/remove 双向 append wt-family-registry.jsonl（O_APPEND 短行），
// git-guard janitor sweep 读册代清＋容忍撕裂尾行；读写两侧路径同源（WT_FAMILY_REGISTRY 测试缝）。
// 挂账（goal spec 8）：TUI 端到端（同 server runtime，增量价值低）；API 年轻（2026-06 引入）
// 升级漂移→升级后重跑探针；canonical 边界（worktree env 会话取主仓 strategy）待部署后复验。
// v2.6.7 真机 serve 探针已实证：注册（create/list/remove 全链路）、编码/公式双形态、jsonl
// 双向、拒因 message 透传、remove force 语义——A9 canonical 一项仍挂账。
// 与 git-guard 的判名谓词为同源语义拷贝（仓惯例插件零耦合），漂移防护＝tests/wt-name-cases.tsv
// 共享夹具（F7）＋wt-strategy-selftest.sh。
// Kill switch: WT_STRATEGY_OFF=1 → setup 零注册（插件惰性，服务级生效）。

import { execFile } from "node:child_process";
import { appendFileSync, existsSync, mkdirSync, readFileSync } from "node:fs";
import { randomBytes } from "node:crypto";
import { basename, dirname, resolve } from "node:path";

type WtCreateInput = { sourceDirectory?: string; directory?: string; branch?: string };
type WtRemoveInput = { directory?: unknown; force?: unknown };
type RegRow = { op?: string; path?: string; root?: string; branch?: string };
type Ctx = { worktree?: { transform(fn: (editor: { add(def: unknown): unknown }) => void): unknown } };

const NAME_MAX = 200; // 文件名分量安全上限；超长拒（goal spec 2）
const WT_NAME_RE = /^.+__wt-.+__[0-9]{8}(-[A-Za-z0-9]{4})?$/; // 与 git-guard.ts WT_NAME_RE 同源语义（F7 共享夹具防漂移）
const wtNameOk = (name: string) => !name.includes("/") && !/\s/.test(name) && WT_NAME_RE.test(name); // 同源语义拷贝（registry 防伪用，终闸 B6）
const NAME_RULE = `name 须公式 <REPO>__wt-<TYPE>-<BRIEF>__<MMDDHHMM>[-4位随机]（例 repo__wt-fix-bug__12240935-ab12），或 TYPE-BRIEF 编码（例 fix-login，本插件代铸全公式），禁斜杠/空白/../、≤${NAME_MAX} 字符。`;

// Worktree.OperationError 无法从二进制 import class——按实测形态 duck-type（name＋forceRequired；
// v2.6.7 真机 serve 探针实证：拒因经 core 包装为 WorktreeError 后 message 原文透传客户端）
const opErr = (msg: string, forceRequired?: boolean) =>
  Object.assign(new Error(`[gy-worktree-strategy] ${msg}`), {
    name: "Worktree.OperationError",
    _tag: "Worktree.OperationError",
    forceRequired: forceRequired === true ? true : null,
  });

// 信任边界 sanitize（goal spec 2，全分支复检）：禁斜杠（含 ../）、禁 ..、禁空白、超长拒
const sanitizeOk = (name: unknown) =>
  typeof name === "string" &&
  name !== "" &&
  !name.includes("/") &&
  !name.includes("..") &&
  !/\s/.test(name) &&
  name.length <= NAME_MAX;

// 编码名解析（决策梯②前提）：单 dash 非空段切分——与 git-guard.ts encodingOk 同语义
const encodingOf = (name: string) => {
  if (!sanitizeOk(name)) return null;
  const i = name.indexOf("-");
  if (i <= 0 || i === name.length - 1) return null;
  return { type: name.slice(0, i), brief: name.slice(i + 1) };
};

const gitQuiet = (args: string[], cwd?: string) =>
  new Promise<string | null>((res) => {
    execFile(
      "git",
      cwd ? ["-C", cwd, ...args] : args,
      { maxBuffer: 16 * 1024 * 1024, timeout: 10_000, killSignal: "SIGKILL" },
      (err, stdout) => res(err ? null : String(stdout ?? "")),
    );
  });

// 主仓 toplevel：--git-common-dir 对 plain（<main>/.git）与 linked worktree（同回 <main>/.git）
// 都归一到主仓 .git，dirname 即主仓根（bare 仓布局不在本插件射程，挂账头部）
const mainRootOf = async (dir: string) => {
  const common = await gitQuiet(["rev-parse", "--path-format=absolute", "--git-common-dir"], dir);
  return common === null ? "" : dirname(common.trim());
};

const pad2 = (n: number) => String(n).padStart(2, "0");
const stamp = () => {
  const d = new Date();
  return `${pad2(d.getMonth() + 1)}${pad2(d.getDate())}${pad2(d.getHours())}${pad2(d.getMinutes())}`;
};

// 4hex 随机后缀；WT_FAMILY_HEX 测试缝（逗号列循环消费——selftest A4 撞名重掷确定性钉）
const hexList = (process.env.WT_FAMILY_HEX || "")
  .split(",")
  .map((s) => s.trim())
  .filter(Boolean);
let hexI = 0;
const rollHex = () => (hexList.length ? hexList[hexI++ % hexList.length] : randomBytes(2).toString("hex"));

// 注册册路径（与 git-guard.ts 读侧同源；env 缺省 XDG 数据目录）
const REG_PATH =
  process.env.WT_FAMILY_REGISTRY ||
  `${process.env.XDG_DATA_HOME || `${process.env.HOME}/.local/share`}/opencode/wt-family-registry.jsonl`;

const regAppend = (row: Record<string, unknown>) => {
  try {
    mkdirSync(dirname(REG_PATH), { recursive: true });
    appendFileSync(REG_PATH, `${JSON.stringify(row)}\n`); // 'a' flag＝O_APPEND 短行
  } catch (e) {
    console.error(`[gy-worktree-strategy] registry append error: ${(e as Error)?.message}`);
  }
};
// 折叠读取：path → 末行记录（op=create＝在册；tombstone＝已清）；撕裂/坏行跳过
const regFold = () => {
  const out = new Map<string, RegRow>();
  try {
    const lines = readFileSync(REG_PATH, "utf8").split("\n");
    for (const l of lines) {
      if (!l.trim()) continue;
      let r: { op?: string; path?: string };
      try {
        r = JSON.parse(l);
      } catch {
        continue;
      }
      if (r && (r.op === "create" || r.op === "tombstone") && typeof r.path === "string") out.set(r.path, r);
    }
  } catch {
    /* ENOENT＝空册 */
  }
  return out;
};

// 决策梯①②产出「名字工厂」（撞名重掷只换随机后缀）；③在此抛 OperationError
const nameFactoryOf = (raw: unknown, root: string) => {
  if (typeof raw !== "string" || raw === "") throw opErr(`缺 name（建议路径 basename 为空）。${NAME_RULE}`);
  if (raw.includes("__wt-")) {
    if (/^.+__wt-.+__[0-9]{8}-[A-Za-z0-9]{4}$/.test(raw)) return () => raw.replace(/-[A-Za-z0-9]{4}$/, `-${rollHex()}`);
    if (/^.+__wt-.+__[0-9]{8}$/.test(raw)) return () => `${raw}-${rollHex()}`; // 缺随机后缀自动补（梯①）
    throw opErr(`name「${raw.slice(0, 80)}」含 __wt- 但不合公式。${NAME_RULE}`);
  }
  const enc = encodingOf(raw);
  if (!enc) throw opErr(`name「${raw.slice(0, 80)}」不可解析（须公式或 TYPE-BRIEF 编码）。${NAME_RULE}`);
  return () => `${basename(root)}__wt-${enc.type}-${enc.brief}__${stamp()}-${rollHex()}`;
};

const create = async (input: WtCreateInput) => {
  const root = input?.sourceDirectory ? await mainRootOf(input.sourceDirectory) : "";
  if (!root) throw opErr(`sourceDirectory 非 git 仓，无法落位（${input?.sourceDirectory || "缺参"}）`);
  const mk = nameFactoryOf(input?.directory ? basename(input.directory) : "", root);
  let name = mk();
  if (!sanitizeOk(name)) throw opErr(`铸名未过 sanitize：${name.slice(0, 80)}。${NAME_RULE}`); // 梯①②终检（goal spec 2，公式分支同复检）
  if ((await gitQuiet(["check-ref-format", "--branch", name], root)) === null)
    throw opErr(
      `铸名不合 git refname 规则（name=${name.slice(0, 80)}）；TYPE/BRIEF 须避开 .. ~ ^ : ? * [ ] 等禁字。${NAME_RULE}`,
    );
  const branchOverride = typeof input?.branch === "string" && input.branch ? input.branch : "";
  if (branchOverride && (await gitQuiet(["check-ref-format", "--branch", branchOverride], root)) === null)
    throw opErr(`branch 入参不合 git refname 规则（branch=${branchOverride.slice(0, 80)}）。${NAME_RULE}`); // ocr r2：override 此前绕过校验
  const parent = dirname(root);
  let path = "",
    branch = "";
  for (let i = 0; ; i++) {
    branch = branchOverride || name; // 分支随名同掷（终闸 B2：只掷名不掷分支→分支撞名自愈死＋目录名≠分支名树）
    const p = resolve(parent, name);
    const busy =
      existsSync(p) || (await gitQuiet(["rev-parse", "-q", "--verify", `refs/heads/${branch}`], root)) !== null;
    if (!busy) {
      path = p;
      break;
    }
    if (i >= 3) throw opErr(`撞名自愈失败——初掷＋3 次重掷均撞（目录或分支已存在）：${p}。${NAME_RULE}`);
    name = mk();
  }
  const out = await gitQuiet(["worktree", "add", "-b", branch, path], root);
  if (out === null) throw opErr(`git worktree add 失败（branch=${branch} path=${path}）`);
  regAppend({ v: 1, op: "create", path, root, branch, ts: Date.now() }); // janitor jsonl 唯一通道（F6）
  return { directory: path };
};

const remove = async (input: WtRemoveInput) => {
  const dir = input?.directory ? resolve(String(input.directory)) : "";
  if (!dir) throw opErr("remove 缺 directory");
  const row = regFold().get(dir);
  if (row?.op !== "create")
    throw opErr(
      `remove 拒绝——${dir} 非本 strategy 登记树（无 create 记录）；bash/agora 手建树走 git worktree remove 或 janitor 代清`,
    ); // F4：非自有拒绝，无 git 回退
  if (!row.root || !wtNameOk(basename(dir)) || resolve(dirname(dir)) !== resolve(dirname(row.root)))
    throw opErr(`remove 拒绝——${dir} 登记行防伪不过（basename/父目录与 root 不符）`); // 终闸 B6：册污染行不得驱动强删（sweep 同款防伪）
  if (!existsSync(dir)) {
    regAppend({ v: 1, op: "tombstone", path: dir, ts: Date.now() }); // 自有已删＝no-op＋tombstone（F4 幂等语义）
    return;
  }
  const flags = input?.force ? ["--force"] : [];
  if ((await gitQuiet(["worktree", "remove", ...flags, dir], row.root || dir)) === null)
    throw opErr(`worktree remove 失败（树未净/有锁？）——以 force:true 重试：${dir}`, true);
  // 分支只在树与主干 HEAD 一致时随树删（ocr r2 high：worktree remove 只查树净，已提交未合并内容经 -D 即灭，
  // 仅 reflog 可捞——janitor 代清有 tree==主干 前提，显式 remove 无，故在此补同款判定；不一致→留分支＋可见提示）。
  // 判定走 diff --quiet（rc=0＝树一致含 squash 整合；rc≠0 与真错误都折成 null→保守保留）
  if (row.branch && (await gitQuiet(["rev-parse", "--verify", `refs/heads/${row.branch}`], row.root || dir)) !== null) {
    const tip = await gitQuiet(["rev-parse", "HEAD"], row.root || dir);
    const sameTree = tip === null ? null : await gitQuiet(["diff", "--quiet", tip.trim(), row.branch], row.root || dir);
    if (sameTree !== null) {
      if ((await gitQuiet(["branch", "-D", row.branch], row.root || dir)) === null)
        console.error(`[gy-worktree-strategy] branch -D 失败（分支他处占用/已清，可人工核查）：${row.branch}`); // 树已删不回滚，失败可见化（终闸 B4/A3）
    } else
      console.error(
        `[gy-worktree-strategy] 分支树与主干 HEAD 不一致，保留不删（免灭未合并提交；确认后人工 git branch -D）：${row.branch}`,
      );
  }
  regAppend({ v: 1, op: "tombstone", path: dir, ts: Date.now() });
};

const list = async (sourceDirectory?: string) => {
  const root = sourceDirectory ? await mainRootOf(sourceDirectory) : "";
  if (!root) return [];
  const out = [{ directory: root, type: "root" }];
  for (const [p, r] of regFold())
    if (r.op === "create" && r.root === root && existsSync(p)) out.push({ directory: p, type: "worktree" }); // 只报自有＋roots（A6）；带外已清过滤（A5）
  return out;
};

export default {
  id: "gy-worktree-strategy",
  setup(ctx: Ctx) {
    if (process.env.WT_STRATEGY_OFF === "1") return;
    const wt = ctx?.worktree;
    if (!wt || typeof wt.transform !== "function") return; // API 缺席（旧版 opencode）：惰性退出
    wt.transform((editor) => {
      if (editor && typeof editor.add === "function") editor.add({ id: "family", create, remove, list });
    });
  },
};
