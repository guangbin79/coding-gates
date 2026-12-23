# batch-edit 审计与归桶纪律

## 教训
- reason 归桶（ag-6b2b2bd77ebe72，评审环 R1）：明细行内嵌模型可控 path（runBatch 原样拼接，Linux 文件名合法含 `\n`/`: `），对 resultText 全局 fold 会连 runBatch 自身的合法行分隔符一起毁掉——正确姿势是**以输入真值折单行**：hook 手里有 `event.input.edits[].path`，仅对含换行的 path 做 `split(path).join(folded)` 精确重组（files 字段 F49 S-2「恰一行不可伪造」消毒的等价物）。
- 成功明细行 `[idx] path:N`（`:数字` 结尾、无空格）与失败明细行 `[idx] path: 原因`（`: ` 带空格）靠「冒号后有无空格」区分——正则锚 `/^\[\d+\] /` 配 `:/\d+$/` 排除，勿用全局行内容猜测。
- 归桶输出必须封闭枚举字面量（勿透传报文片段进日志）；`adversarial` path 仍可在自己行内塞 `: 伪造原因` 串偏统计桶（文本协议无转义，属接受边界——模型伪造自己的审计行），修不掉的残余如实留注释。

## 验收口径
- `bun batch-edit/batch-edit.test.ts` 全绿；A17 组覆盖全桶＋多行 path 回归（换行 path 失败批仍归 file_not_found，不串 other）。
