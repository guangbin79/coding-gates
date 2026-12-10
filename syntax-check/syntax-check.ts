// syntax-check/syntax-check.ts — agent 写/改 .sh/.py 后自动跑语法检查，失败时把摘要追加进工具输出，当场喂回模型
// 只做语法层（bash -n / ast.parse）；lint（shellcheck/ruff）不进钩子，避免既有欠账噪音
// 通过时完全静默（零 context 开销）
// 2.5.1 实测（2026-12-10 ses_da20a0df1ffeBWHuSyNGYo6dw3）：write 的 args 在 input.path（无 filePath）；
// 结果文本在 result.output(string) 与 result.content([text]) 双字段——两处都追加，缺一则模型不可见
import { execFile } from "node:child_process"

const PY_SYNTAX_CHECK = `
import ast, sys
try:
    ast.parse(open(sys.argv[1], encoding="utf-8").read(), sys.argv[1])
except SyntaxError as e:
    print(f"{e.filename}:{e.lineno}:{e.offset}: {e.msg}")
    sys.exit(1)
except FileNotFoundError:
    sys.exit(0) # 写后即删（多 agent 并发），无可检查内容——静默，防假 FAIL
except (UnicodeDecodeError, OSError) as e:
    print(f"{sys.argv[1]}: {type(e).__name__}: {e}")
    sys.exit(1)
`

function run(cmd, args) {
  return new Promise((resolve) => {
    execFile(cmd, args, { timeout: 10000 }, (err, stdout, stderr) => {
      if (err && (err.code === "ENOENT" || err.code === "EACCES" || err.code === "EPERM")) return resolve(null) // 检查工具缺失/不可执行，静默跳过
      resolve({ ok: !err, out: `${stdout}${stderr}`.trim() || (err && err.message) || "" })
    })
  })
}

async function check(file) {
  const parts = []
  if (/\.sh$/i.test(file)) {
    const r = await run("bash", ["-n", file])
    if (r && !r.ok) parts.push(`bash -n FAIL: ${r.out.split("\n").slice(0, 2).join(" | ")}`)
  }
  if (/\.py$/i.test(file)) {
    const r = await run("python3", ["-c", PY_SYNTAX_CHECK, file])
    if (r && !r.ok) parts.push(`python syntax FAIL: ${r.out.split("\n").slice(0, 2).join(" | ")}`)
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
        if (!file.startsWith("/")) file = `${process.cwd()}/${file}`
        if (!/\.(sh|py)$/i.test(file)) return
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
