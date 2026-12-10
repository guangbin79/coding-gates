// syntax-check/syntax-check.ts — agent 写/改 .sh/.py 后自动跑语法检查，失败时把摘要追加进工具输出，当场喂回模型
// 只做语法层（bash -n / ast.parse）；lint（shellcheck/ruff）不进钩子，避免既有欠账噪音
// 通过时完全静默（零 context 开销）
import { execFile } from "node:child_process"

const PY_SYNTAX_CHECK = `
import ast, sys
try:
    ast.parse(open(sys.argv[1]).read(), sys.argv[1])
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
      if (err && err.code === "ENOENT") return resolve(null) // 检查工具缺失，静默跳过
      resolve({ ok: !err, out: `${stdout}${stderr}`.trim() })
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
    await ctx.tool.hook("execute.after", async (event) => {
      if (event.status !== "completed") return
      if (event.tool !== "write" && event.tool !== "edit") return
      let file = event.input?.filePath
      if (!file) return
      if (!file.startsWith("/")) file = `${process.cwd()}/${file}` // cwd-relative drift：server cwd≠会话 cwd（兄弟插件同款防御，e2e S10 实证）
      if (!/\.(sh|py)$/i.test(file)) return
      const report = await check(file)
      if (!report) return
      if (event.result && typeof event.result.output === "string") {
        event.result.output = `${event.result.output}\n\n[syntax-check] ${report}`
      }
    })
  },
}
