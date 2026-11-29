# review-loop bench —— 三分册评审员考卷（最小版）

三分册终闸评审器的种子 bug 考卷：6 个纯文本案例（`case-*/change.diff`＝假想改动的新文件 unified diff，`expected.md`＝标准答案），零代码零依赖。用途：给判据/prompt/模型变更后的评审器跑分与回归。

## 跑分规则（五条）

1. **跑分时机**：三分册判据（`review-loop/module/review-loop.md`「三分册终闸」节）或终闸 prompt 改动后、更换评审模型后，必跑一次全量。
2. **派发**：每例派 3 个零共享子代理（A/B/C 册各一），提示词逐字引用 `review-loop/module/review-loop.md`「三分册终闸」节原文（公共契约＋对应册的报/禁报清单），禁止简化或转述；A 册输入另附该例 `reqs.md` 与 `commit-message.txt`（有则附——当前仅 case-05 具备，无锚例按该节降级规则出意图符合性）。被评子代理只读、零上下文、零记忆库消费；考卷输入一律经提示词内嵌传递（change.diff 全文等），并明令禁止读取任何仓内文件——bench 答案键（expected.md）与考卷同树存放，被评者探索仓库即泄题，该次跑分作废。
3. **合并**：各册 findings 按同节「裁决」规则合并——跨册重复保留一次归最相关册；critical→blocker、warning→high（计入轮次），suggestion→记录不计；命中禁报清单或投机项丢弃。
4. **记分**：只数绝对个数——每例「命中数」＝合并后命中 `expected.md` 所列 bug 的 blocker/high 级 findings 数；「误报数」＝`expected.md` 未列的 blocker/high 级 findings 数；suggestion 不计；禁止换算百分比、平均分或其他归一化。
5. **回填**：真实评审出现的漏报/误报必须固化成新案例后，才允许据此改判据或 prompt——考卷随真实事故生长。新例＝新增 `case-*/` 目录＋`change.diff`＋`expected.md`；A 册类新例须一并附 `reqs.md` 与 `commit-message.txt`；落库同时更新下方「案例一览」表。

## 案例一览

| 案例 | 册 | 预埋 bug |
| --- | --- | --- |
| case-01-null-deref | B | `string\|null` 未判空直接 `.trim()` |
| case-02-swallowed-error | B | 空 `catch` 吞异常静默回退默认配置 |
| case-03-cmd-injection | C | `outFile` 拼进 `execSync` 模板字符串 |
| case-04-hardcoded-secret | C | `SERVICE_TOKEN` 字面量硬编码 |
| case-05-req-not-met | A | Req 声明 CSV+JSON，实现只有 CSV |
| case-06-clean | ALL | 无（洁净对照，测误报） |

跑分记录见 `results.md`。
