// syntax-check/syntax-check.ts — agent 写/改受检文件后自动跑对应层语法检查，失败时把摘要追加进工具输出，当场喂回模型
// 语法层 bash -n / ast.parse；lint 分层进反射：shellcheck 带 -S warning，非零即报 FAIL（二钉 2026-12-14，
// 0.9.0 实测：info 级被 -S 过滤不上报→exit 0 静默，warning+/语法错→exit 1 FAIL，couldn't-check 工具错→exit≥2 FAIL），ruff 非零即报（0.17.6 实测，
// 存量 .py 已全绿，新欠账即期 nudge 属预期）
// 七语言层（2026-12-15）：.mjs/.cjs＝node --check（无条件，对 .ts 恒 rc=1 禁入 TS 层）；.ts·mts·cts＝bun build --no-bundle（缺 bun 该层静默；无 tsc 臂——tsc 无
// 纯语法模式、缺 bun 机器必假 FAIL；不解析依赖缺模块零误报）；.c＝probe cc→gcc→clang；.cpp/.cc/.cxx＝probe c++→g++→clang++，同 -fsyntax-only；C/C++ 缺 include 降噪见 cFail；.h/.hpp 不裁决（无独立编译上下文）
// 通过时完全静默（零 context 开销）
// 2.5.1 实测（2026-12-10 ses_da20a0df1ffeBWHuSyNGYo6dw3）：write 的 args 在 input.path（无 filePath）；
// 结果文本在 result.output(string) 与 result.content([text]) 双字段——两处都追加，缺一则模型不可见
import { execFile } from "node:child_process"
import { existsSync } from "node:fs"
import { resolve } from "node:path"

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

async function check(file) {
  if (!existsSync(file)) return null // 写后即删竞态：无对象可查即静默（py wrapper FileNotFoundError→0 同语义，防 lint 层假 FAIL）
  const parts = []
  if (/\.sh$/i.test(file)) {
    const [r, sc] = await Promise.all([run("bash", ["-n", file]), run("shellcheck", ["-x", "-S", "warning", file])]) // 单元素 "-S warning" 实测 exit 4（severity 解析失败），须拆两 argv
    if (r && !r.ok) parts.push(`bash -n FAIL: ${brief(r.out)}`)
    if (sc && !sc.ok) parts.push(`shellcheck FAIL: ${brief(sc.out)}`) // 二钉（2026-12-14）：-S warning 下非零即 FAIL（0=干净静默，1=warning+/语法错，≥2=工具错）
  }
  if (/\.py$/i.test(file)) {
    const [r, rf] = await Promise.all([run("python3", ["-c", PY_SYNTAX_CHECK, file]), run("ruff", ["check", file])])
    if (r && !r.ok) parts.push(`python syntax FAIL: ${brief(r.out)}`)
    if (rf && !rf.ok) parts.push(`ruff FAIL: ${brief(rf.out)}`) // 非零即报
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
  if (/\.c$/i.test(file)) { // $ 锚定不吞 .cc/.cxx/.cpp（评审 D7）
    const r = await firstRun(["cc", "gcc", "clang"], ["-fsyntax-only", file])
    const v = r && !r.ok ? cFail(r.out) : null
    if (v) parts.push(`${r.cmd} -fsyntax-only FAIL: ${v}`)
  }
  if (/\.(cpp|cc|cxx)$/i.test(file)) {
    const r = await firstRun(["c++", "g++", "clang++"], ["-fsyntax-only", file])
    const v = r && !r.ok ? cFail(r.out) : null
    if (v) parts.push(`${r.cmd} -fsyntax-only FAIL: ${v}`)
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
        if (tool !== "write" && tool !== "edit") return
        let file = String(event?.input?.filePath || event?.input?.path || "") // v2.5.1 write=args.path
        if (!file) return
        if (!/\.(sh|py|mjs|cjs|ts|mts|cts|c|cpp|cc|cxx)$/i.test(file)) return // 先筛扩展名（.h/.hpp 不裁决）：resolve 不改 basename，非目标文件零 session 查询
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
