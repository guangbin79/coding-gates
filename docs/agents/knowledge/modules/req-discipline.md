# 需求纪律（req-discipline）

> 2026-12-29 自 ~/.dotfiles/docs/agents/knowledge/modules/ 迁入（组件规则随组件，真源本仓；文内指 dotfiles 的链接为历史引用）
> Last updated: 2026-12-27

本模块定义需求纪律 v2：测试先行的需求契约——测试内带 `Req: <id>` 标签、scratch 微条目、需求只替代不改写（supersede-never-edit）、合并前 `req-check` 门禁。它是 AGENTS.md `## 需求纪律` 节的 `详细:` 指针目标；按 AGENTS.md 读写元规则（索引只写清单、说明放详细页），全部细节沉淀于本页。

## 用法节律

| 时刻 | 动作 | 耗时 |
|---|---|---|
| 开工前 | req-gate 快检（第7维含用例盘点）+ 测试带 `Req: <id>` 标签 + scratch 一行 | 30-60s |
| 写码中发现新需求 | scratch 一行，继续干活 | 30s |
| 每次 commit | trailer 一行 `Req: <id>` | 5s |
| 合并前 | 全量测试 + `req-check` 双绿 | 既有流程 +1 命令 |
| 每周 | `req-check` 看 parked 清单=产品债 | 0 |

## 三行规则（以 `.agent/AGENTS.global.md` `## 需求纪律` 节为准）

三行规则每会话经 AGENTS.md 注入，本页不引原文（2026-09-20 移除镜像块：曾双源漂移，且自含指回本页的指针）。

## scratch.md 冻结格式与状态机

```
R-{slug} | YYYY-MM-DD | src(commit哈希/一句话来源) | test定位符(ctest -R x / pytest 路径::用例 / 脚本路径) | status
status ∈ active | done | parked | dropped | page:{feature}
```

- active=活需求；done=已收敛；parked=暂停（req-check 豁免）；dropped=死（代码残留其标签算红，逼清理）；page:xxx=已升契约页
- dropped/parked 变更：原因写进当次 commit message（scratch 行只记 status，墓碑行只记替代关系）
- 同条目第 2 次 revise 或任务数>1 → 建 `docs/reqs/{feature}.md` 契约页，原行 status 改 `page:{feature}`
- 契约页模板：`# {feature} 契约` + `> status: active|converged|dropped|parked` + 逐条 `## R{n} 一句话 (日期)`，字段：src（可选 `→ xp: <decision-id>` 指针，Why 不复述）/ test / supersedes / tasks；被替代条目只留 `> Superseded by: R{n} (日期)` 墓碑行
- 升级触发器（触发前禁止加任何机器）：revise≥2 的条目 ≥3 个 / 活页 >10 / 跨页冲突 1 次 → 届时才评估 v3（工具扩展/skill/spec-kit）

## req-check 判定语义（v1）

判定语义（v1 范围：仅 scratch.md + 代码标签；不扫契约页）：

- 入口：CWD=仓根；无 `docs/reqs/scratch.md` → 打印 `no docs/reqs - nothing to check`，exit 0
- 条目行：非 `#` 开头且含 ≥5 个 `|` 分隔字段；id=第1列、test=第4列、status=第5列（均去首尾空格）；`active` = status 严格等于 active
- 代码标签：git 仓内 `git grep`，非 git 仓回退 `grep -r`；模式 `Req: [A-Za-z0-9][A-Za-z0-9/_-]*`；`grep -o` 全量提取；排除 `docs/reqs` 与 `.git`
- [code-dangling]：标签 id 无任何条目，或条目 status=dropped（死需求残留引用 → 红）
- [orphan-def]：active 条目 id 在代码标签集零出现（活需求无实现痕迹 → 红）
- [no-test]：active 条目 test 字段为空或 `-`（记录红线 → 红）
- parked / done / page:* 条目对 [code-dangling] 豁免；退出码：任一节非空 = 1，全空 = 0
- v1 已知限制（如实记录）：非 docs/reqs 区域的任意文本中 `Req:` 字样会被当作引用

## 形式化验收声明（性质形需求）

性质形需求（验证对象是数学性质而非可观察行为）可在验收节声明形式化验收；声明只是需求条目写法约定，触发时走既有 formal-verify 双臂，不建新通道。

**声明语法**：需求条目验收节加一行 `形式化: <一句话性质>`。两个 surface：dotfiles 源仓契约页（`docs/reqs/{feature}.md`）；agora 任务页（`wiki/tasks/F###.md`）。

**三判据**（全中才可声明，任一不中回退普通测试验收）：
- 核心纯函数：被验逻辑收敛于无 IO/无副作用、可独立求解的函数核
- 全称性质：可写成对全部合法输入成立的不变式（∀ 命题），而非样例枚举
- 函数稳定：签名与语义已收敛，规格不再频繁漂移（合同维护成本随漂移放大）

溯源链：vHarness（形式化验证 Agent 微内核）评估 → agora F458 真账本 899 任务对账实证 → 档3 spec 维护成本分析；2026-12-27 用户裁定落为本约定。

**触发语义**：该函数被评审环矩阵标记为高风险 diff 时，formal-verify 双臂接管（Python 臂＝esbmc Py 前端＋CrossHair 合同臂；bash/TS 显式 SKIP＝无形式化臂，声明自动回退普通测试验收）。

**实证坑**（2026-12-25 工具链口径）：
- CrossHair 对无可检函数返回 rc=0 假绿：合同必须写成 pre:/post: docstring 可检形态，否则降级 SKIP，不得计为通过
- ESBMC 大函数有 OOM 面：选函数时避开巨型函数核

**边界**：形式化保证「规范与代码一致」，不保证「规范与意图一致」——后者由需求评审兜底；有限域性质的穷举测试即完备验证（agora 档1 图性质测试形态），无需合同。

**首例试点**：agora F459 JOURNAL_BYPASS 声明面（待落地后开验）。
