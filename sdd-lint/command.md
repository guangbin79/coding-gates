---
description: sdd-lint——计划文档 Dispatch 字段校验快查：跑 sdd-lint 逐条汇报 findings（拆层后、派发前用）
agent: build
---

对计划文档执行 sdd-lint 校验并逐条汇报。目标路径：$ARGUMENTS（无参时缺省 `docs/superpowers/plans/*.md`）。

执行 `~/.local/bin/sdd-lint <目标路径...>`（无参直接 `~/.local/bin/sdd-lint`），把每条违规（`文件:行号 [Rn] 原因`）原文逐条列出并指回行号，全绿报 `0 findings`。使用时机：计划拆层（writing-plans）完成后、任务派发前，确认 Dispatch 字段结构合法。

约束：只读校验不修改文件；违规由计划作者修复，不自行改写计划文档。
