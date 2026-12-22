# BEDIT1 — batch_edit 三文件同时编辑实测（ag-7fde22）

## 调用是否成功
成功。code mode 中经 `search` 检索确认 `tools.batch_edit` 目录可见后，单次调用传入 `edits` 三条完成三文件同时编辑。

## 返回 applied 原文
```
applied 3/3
[0] .agent/opencode/plugins/batch-edit-live3/t1.txt:1
[1] .agent/opencode/plugins/batch-edit-live3/t2.txt:1
[2] .agent/opencode/plugins/batch-edit-live3/t3.txt:1
```

## 对比说明
逐次 `edit` 需 3 次独立调用（3 轮往返）；本次 `batch_edit` 1 次调用即完成同等改动，且两阶段原子（任一失败整批零写入）。本次实测恰为该工具的目标场景：跨文件 ≥2 处编辑塌缩为 1 轮。

## 断言
- t1.txt = `ALPHA-ONE` ✅
- t2.txt = `BETA-TWO` ✅
- t3.txt = `GAMMA-THREE` ✅（shell 逐文件 cat 比对，ASSERT-PASS）
