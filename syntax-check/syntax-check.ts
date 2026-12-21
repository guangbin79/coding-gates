// syntax-check/syntax-check.ts — agent 写/改受检文件后自动跑对应层语法检查，失败时把摘要追加进工具输出，当场喂回模型
// 语法层 bash -n / ast.parse；lint 分层进反射：shellcheck 带 -S warning，非零即报 FAIL（二钉 2026-12-14，
// 0.9.0 实测：info 级被 -S 过滤不上报→exit 0 静默，warning+/语法错→exit 1 FAIL，couldn't-check 工具错→exit≥2 FAIL），ruff 非零即报（0.17.6 实测，
// 存量 .py 已全绿，新欠账即期 nudge 属预期）
// 七语言层（2026-12-15）：.mjs/.cjs＝node --check（无条件，对 .ts 恒 rc=1 禁入 TS 层）；.ts·mts·cts＝bun build --no-bundle（缺 bun 该层静默；无 tsc 臂——tsc 无
// 纯语法模式、缺 bun 机器必假 FAIL；不解析依赖缺模块零误报）；.c＝probe cc→gcc→clang；.cpp/.cc/.cxx＝probe c++→g++→clang++，同 -fsyntax-only；C/C++ 缺 include 降噪见 cFail；.h/.hpp 不裁决（无独立编译上下文）
// C/C++ 臂接编译数据库（ag-131f66 A）：检查前就近找 compile_commands.json（向上逐级＋各级相邻 build/linux-check 类子目录），条目匹配 realpath 归一化一次
// 比对；json 按 mtime 缓存；本文件无条目借同目录邻居 flags；全无条目回退现状裸 probe 链（cFail 口径一字不动）
// 反射去重（ag-131f66 B）：ruff/shellcheck/bash 三臂同款——同文件＋同违规指纹第二次起不重复报（进程内存态，指纹消失复位）；EXE001/002/004 首报附
// chmod hint（非编辑可解）、ruff [*] fixable 附 --fix hint；只提示不自动修复
// 通过时完全静默（零 context 开销）
// 2.5.1 实测（2026-12-10 ses_da20a0df1ffeBWHuSyNGYo6dw3）：write 的 args 在 input.path（无 filePath）；
// 结果文本在 result.output(string) 与 result.content([text]) 双字段——两处都追加，缺一则模型不可见
import { execFile } from "node:child_process"
import { existsSync, readFileSync, realpathSync, statSync } from "node:fs"
import { dirname, join, resolve } from "node:path"

const PY_SYNTAX_CHECK = `
import ast, sys
try:
    ast.parse(open(sys.argv[1], encoding="utf-8-sig").read(), sys.argv[1]) # utf-8-sig 剥 BOM：真解释器/ruff 都收 BOM，wrapper 拒即假 FAIL（评审环 B册 F1）
except SyntaxError as e:
    print(f"{e.filename}:{e.lineno}:{e.offset}: {e.msg}")
    sys.exit(1)
except FileNotFoundError:
    sys.exit(0) # 写后即删（多 agent 并发），无可检查内容——静默，防假 FAIL
except (UnicodeDecodeError, OSError) as e:
    print(f"{sys.argv[1]}: {type(e).__name__}: {e}")
    sys.exit(1)
`

function run(cmd, args, timeoutMs = 10000) {
  return new Promise((resolveP) => {
    execFile(cmd, args, { timeout: timeoutMs }, (err, stdout, stderr) => {
      if (err && (err.killed || err.code === "ENOENT" || err.code === "EACCES" || err.code === "EPERM")) return resolveP(null) // 工具缺失/不可执行/超时皆 fail-open 静默，不冒充检查结论
      resolveP({ ok: !err, code: err ? err.code : 0, out: `${stdout}${stderr}`.trim() || (err && err.message) || "" })
    })
  })
}

const brief = (s) => s.split("\n").slice(0, 2).join(" | ") // FAIL 摘要两行封顶

async function firstRun(cmds, args) { // probe 链：null（缺/不可执行/超时）试下一个，全 null → 调用方静默跳过该层；链共享 10s 预算防逐候选叠加（终闸 B 册 F3）
  const t0 = Date.now()
  for (const cmd of cmds) {
    const left = 10000 - (Date.now() - t0)
    if (left <= 0) return null
    const r = await run(cmd, args, left)
    if (r) return { cmd, ...r }
  }
  return null
}

// C/C++ 降噪（口径钉死 2026-12-15 评审单 v2）：仅含 "error:" 的行参与裁定；全部命中缺文件指纹（gcc 口径 "No such file or directory" ∪
// clang 口径 "file not found" ∪ 缺输入第二行 "no input files"——argv 恒带文件该串不会单独出现）→ null＝静默（宽松指纹兼吞写后即删竞态
// "gcc: error: x.c: ...: No such file..." 两行形态，终闸 B 册 F1）；任一非指纹 → FAIL 摘要；
// 无裁定行的 rc≠0 按原样摘要 FAIL，空输出静默同 fail-open；"In file included from" 伴生行不含 "error:" 不参与裁定
function cFail(out) {
  const errs = out.split("\n").filter((l) => l.includes("error:"))
  if (errs.length && errs.every((l) => /No such file or directory|file not found|no input files/i.test(l))) return null
  return brief(errs.length ? errs.join("\n") : out)
}

// —— B. 反射去重：同文件＋同违规指纹第二次起不重复报（ag-131f66）——进程内存态，按 file+arm 分键；每次全量置换指纹集＝
// 指纹消失自动复位（修复后复写同违规会再报）；工具干净退出也复位。指纹取违规形态行（shellcheck SC/EXE 行、ruff 代码/定位行、
// bash -n 全输出）；无违规形态行（工具错 rc≠0）退整输出单指纹照报不吞
const seenViol = new Map() // `${file}\u0000${arm}` → 当前活跃指纹行集
const violKey = (f, a) => `${f}\u0000${a}`

function dedupReport(file, arm, label, out, re) {
  const lines = out.split("\n").filter((l) => re.test(l))
  const ls = lines.length ? lines : [out.trim()] // 工具错（无违规形态行）：整输出单指纹，二钉非零即报语义不吞
  const key = violKey(file, arm)
  const fresh = ls.filter((l) => !seenViol.get(key)?.has(l))
  seenViol.set(key, new Set(ls))
  if (!fresh.length) return null
  let msg = brief(fresh.join("\n"))
  if (fresh.some((l) => /EXE00[124]\b/.test(l))) msg += ` | fix hint: chmod +x ${file}（非编辑可解）`
  if (fresh.some((l) => l.includes("[*]"))) msg += ` | fix hint: ruff check --fix ${file}` // ruff full/concise 格式 fixable 标记均为 [*]
  return `${label} FAIL: ${msg}`
}

// —— A. C/C++ 编译数据库臂（ag-131f66）——ccdb 缓存按 mtime（进程内存态）；条目路径 realpath 归一化一次比对（禁递归展开
// symlink 链）；flags 仅留解析相关（-I/-isystem/-include/-D/-std），剥 -o 连值/-c/被检文件；运行走 firstRun，条目编译器领队、
// 不在位落回 probe 链——10s 预算共享不变；全无条目＝现状裸跑，cFail 口径不动
const ccdbCache = new Map() // ccdb 路径 → {mtime, ents:[{real, cc, args}]}
const CC_KEEP = /^-(I|isystem|include|D|std=)/
const CC_LEAD = /^(?:[a-z0-9_.+-]+-)?(?:cc|gcc|clang|c\+\+|g\+\+|clang\+\+)(?:-[0-9]+)?$/ // argv[0] 全 token 白名单（禁一切路径形态——repo 内容不得静默决定 hook 内被执程序，R1-C1/R2-B-W1；wrapper 与绝对路径条目弃用落裸跑 flags 兜底；三元组前缀＋-12 版本尾放行版本化/交叉工具链，R2-A/B-S1 防交叉仓静默降级）

function ccArgs(toks, self) {
  const stem = self.replace(/.*\//, "")
  const out = []
  for (let i = 1; i < toks.length; i++) {
    const t = toks[i]
    if (t === "-o") { i++; continue }
    if (t === "-c" || t === self || t.endsWith("/" + stem)) continue
    if (!CC_KEEP.test(t)) continue
    out.push(t)
    if ((t === "-I" || t === "-isystem" || t === "-include" || t === "-D") && toks[i + 1] && !toks[i + 1].startsWith("-")) out.push(toks[++i]) // 两段式 -I/-isystem/-include/-D 值（-D FOO 剥值即 gcc 吞后随 flag 当宏名→干净文件假 FAIL，评审环 R1-B3）
  }
  return out
}

function loadCcdb(path) {
  let m = 0
  try { m = statSync(path).mtimeMs } catch { return { ents: [] } }
  const hit = ccdbCache.get(path)
  if (hit && hit.mtime === m) return hit
  let ents = []
  try {
    const base = dirname(path)
    ents = JSON.parse(readFileSync(path, "utf8"))
      .filter((e) => e && typeof e.file === "string" && (typeof e.command === "string" || Array.isArray(e.arguments)))
      .map((e) => {
        const toks = Array.isArray(e.arguments) ? e.arguments.map(String) : (String(e.command).match(/"[^"]*"|'[^']*'|\S+/g) || []).map((t) => t.replace(/^["']|["']$/g, ""))
        const raw = resolve(String(e.directory || base), e.file)
        let real
        try { real = realpathSync(raw) } catch { real = raw }
        const lead = toks[0] && !toks[0].includes("/") && CC_LEAD.test(toks[0]) ? toks[0] : ""
        return { real, cc: lead, args: ccArgs(toks, raw) }
      })
      .filter((e) => e.cc && e.args.length)
  } catch {} // 坏 json＝空库，同全无条目回退裸跑
  const rec = { mtime: m, ents }
  ccdbCache.set(path, rec)
  return rec
}

function findCcdb(dir) { // 被检目录向上逐级；各级兼看相邻 build/linux-check 类子目录
  for (let d = dir; ; d = dirname(d)) {
    for (const p of [join(d, "compile_commands.json"), join(d, "build", "linux-check", "compile_commands.json")]) if (existsSync(p)) return p
    if (dirname(d) === d) return null
  }
}

async function cCheck(file, cmds) {
  let lead = cmds
  let args = ["-fsyntax-only", file]
  const ccdb = findCcdb(dirname(file))
  if (ccdb) {
    let real
    try { real = realpathSync(file) } catch { real = resolve(file) }
    const { ents } = loadCcdb(ccdb)
    const self = ents.find((e) => e.real === real)
    const nb = self ? null : ents.find((e) => dirname(e.real) === dirname(real)) // 本文件条目优先；无则借同目录邻居（异目录条目不借）
    if (self) {
      lead = [self.cc, ...cmds]
      args = [...self.args, "-fsyntax-only", file]
    } else if (nb) {
      args = [...nb.args, "-fsyntax-only", file] // 邻居仅借 flags：编译器仍走本语言 probe 链（借 c++ 领队编 .c＝假 FAIL，评审环 R1-B2）
    }
  }
  const r = await firstRun(lead, args)
  const v = r && !r.ok ? cFail(r.out) : null
  return v ? `${r.cmd} -fsyntax-only FAIL: ${v}` : null
}

async function check(file) {
  if (!existsSync(file)) return null // 写后即删竞态：无对象可查即静默（py wrapper FileNotFoundError→0 同语义，防 lint 层假 FAIL）
  const parts = []
  if (/\.sh$/i.test(file)) {
    const [r, sc] = await Promise.all([run("bash", ["-n", file]), run("shellcheck", ["-x", "-S", "warning", file])]) // 单元素 "-S warning" 实测 exit 4（severity 解析失败），须拆两 argv
    // 去重臂（ag-131f66 B）：同指纹第二次起零后缀；干净退出即复位（指纹消失语义）；指纹行取 SC/EXE 码行（0.9 caret 格式 "SC2034 (warning)" ∪ gcc 格式 "[SC2034]"，URL 行 wiki/SC2034 不命中）
    if (r && !r.ok) { const v = dedupReport(file, "bash", "bash -n", r.out, /\S/); if (v) parts.push(v) } else if (r) seenViol.delete(violKey(file, "bash"))
    if (sc && !sc.ok) { const v = dedupReport(file, "shellcheck", "shellcheck", sc.out, /\[(?:SC|EXE)\d+\]|(?:SC|EXE)\d+ \(/); if (v) parts.push(v) } else if (sc) seenViol.delete(violKey(file, "shellcheck"))
  }
  if (/\.py$/i.test(file)) {
    const [r, rf] = await Promise.all([run("python3", ["-c", PY_SYNTAX_CHECK, file]), run("ruff", ["check", file])])
    if (r && !r.ok) parts.push(`python syntax FAIL: ${brief(r.out)}`)
    if (rf && !rf.ok) { const v = dedupReport(file, "ruff", "ruff", rf.out, /(?:^|\s)[A-Z]\d{3,4}(?:\s|\[|$)|^ *--> /); if (v) parts.push(v) } else if (rf) seenViol.delete(violKey(file, "ruff")) // ruff full 格式：代码行/定位行；concise 一行格式同命中
  }
  if (/\.(mjs|cjs)$/i.test(file)) {
    const r = await run("node", ["--check", file])
    // 写后即删竞态：--check 不解析 import，"Cannot find module" 只可能指被检文件本体 → 静默同 fail-open（终闸 B 册 F2；.py FileNotFoundError→0 同语义）
    if (r && !r.ok && !/Cannot find module|ERR_MODULE_NOT_FOUND/i.test(r.out)) parts.push(`node --check FAIL: ${brief(r.out)}`)
  }
  if (/\.(ts|mts|cts)$/i.test(file)) {
    const r = await run("bun", ["build", "--no-bundle", file])
    if (r && !r.ok) parts.push(`bun build FAIL: ${brief(r.out)}`)
  }
  if (/\.c$/i.test(file)) { // $ 锚定不吞 .cc/.cxx/.cpp（评审 D7）；ccdb 臂见 cCheck
    const v = await cCheck(file, ["cc", "gcc", "clang"])
    if (v) parts.push(v)
  }
  if (/\.(cpp|cc|cxx)$/i.test(file)) {
    const v = await cCheck(file, ["c++", "g++", "clang++"])
    if (v) parts.push(v)
  }
  return parts.length ? parts.join("; ") : null
}

export default {
  id: "syntax-check",
  async setup(ctx) {
    // Kill switch: SYNTAX_CHECK_OFF=1 → setup 注册零 hook（插件惰性）。全兄弟同款豁免纪律。
    if (process.env.SYNTAX_CHECK_OFF === "1") return
    await ctx.tool.hook("execute.after", async (event) => {
      try {
        // 异步 handler 全身容错（兄弟同款纪律）：payload drift 只允许静默跳过
        if (event?.status !== "completed") return
        const tool = String(event?.tool || "")
        if (tool !== "write" && tool !== "edit" && tool !== "batch_edit") return // Req: BEDIT1
        const a = event?.input && typeof event.input === "object" ? event.input : {}
        const EXT = /\.(sh|py|mjs|cjs|ts|mts|cts|c|cpp|cc|cxx)$/i
        // batch_edit（Req: BEDIT1）：无合法顶层路径键，取首个命中扩展名的 edits 路径
        // （防诱饵键短路，评审 F1；多条同批逐一检查留待需要再扩）
        let file =
          tool === "batch_edit" && Array.isArray(a.edits)
            ? String(
                a.edits
                  .map((e) => (e && typeof e === "object" ? e.path : ""))
                  .find((v) => typeof v === "string" && v && EXT.test(v)) || "",
              )
            : String(a.filePath || a.path || "") // v2.5.1 write=args.path
        if (!file) return
        if (!EXT.test(file)) return // 先筛扩展名（.h/.hpp 不裁决）：resolve 不改 basename，非目标文件零 session 查询
        if (!file.startsWith("/")) {
          // 相对路径按会话工作区根解析（server cwd 可能≠工作区根）；兜底链 session.location.directory → session.directory → process.cwd()，同 git-guard.ts
          let root = ""
          try {
            const s = event.sessionID ? await ctx.session.get({ sessionID: event.sessionID }) : null
            root = s?.location?.directory || s?.directory || ""
          } catch {} // session 查询失败不阻塞，回落 cwd（fail-open）
          file = resolve(root || process.cwd(), file)
        }
        const report = await check(file)
        if (!report) return
        const suffix = `\n\n[syntax-check] ${report}`
        if (event.result && typeof event.result.output === "string") {
          event.result.output = `${event.result.output}${suffix}`
        }
        if (event.result && Array.isArray(event.result.content)) {
          for (const c of event.result.content) {
            if (c?.type === "text" && typeof c.text === "string") {
              c.text = `${c.text}${suffix}` // 模型可见文本走 content——只写 output 则不可见（2.5.1 实测）
              break
            }
          }
        }
      } catch {} // 自身异常静默吞（fail-open），禁掀翻 server
    })
  },
}
