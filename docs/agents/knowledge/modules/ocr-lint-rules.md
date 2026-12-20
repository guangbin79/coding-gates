# ocr-lint-rules 规则机制纪律

## 教训
- ocr（OpenCodeReview）自定义评审规则发现层级：custom `--rule` > 项目 `.opencodereview/rule.json` > 全局 `~/.opencodereview/rule.json` > 系统内置；按文件粒度首条命中生效——项目层 entry 命中的文件，全局层规则被遮蔽（merge_system_rule 只并系统内置，不并全局）；两层都要须在项目 entry 复制全局要点。
- 规则文件 schema：`{"rules":[{"path":"<doublestar glob>","rule":"<评审指南>","merge_system_rule":bool}]}`；path 支持 `**` 与 `{a,b}` 花括号且 `**/` 前缀可命中仓库根文件（doublestar v4 语义）。
- `merge_system_rule` 缺省/false＝替换命中的系统规则——种子规则必须显式 `true`，否则丢系统内置的正确性/安全/性能维度。
- schema 字段名写错时 ocr 静默回退系统规则不报错：`ocr rules check <文件>` 落 `System built-in` 即「自定义规则未命中」的判层信号（2026-12-20 ag-07e298 前期实证：猜错 schema 零报错回退）。
- 部署模式裁决（2026-12-20 ag-07e298 @5af727f）：仓库持规则文件＋install.sh symlink 到全局层（第 12 个安装目标）＝跨仓单一事实源、编辑即生效无需重装（持续补充机制）；项目级不另做工具面——目标仓根建 `.opencodereview/rule.json` 原生生效（项目特化、全局兜底），上游 alibaba 仓自用此形态（internal/llm/providers.go 专属规则）。See also: [install.sh 变更纪律](install-sh.md)（ocr_rules_hint 遵循其内建 echo＋||true 守恒 0 契约）。

## 验收口径
- 规则文件（ocr-lint-rules/rule.json）改动：`bash tests/ocr-lint-rules-selftest.sh` 全绿（schema/去重/ocr 实弹判层探针，merge 叠加语义已钉死）；install.sh 提示输出改动并入 `bash tests/install_sandbox.sh` 全量自测。
- 部署后单文件验证：`ocr rules check <文件>` 看 Source 行判层（Project/Global/System built-in）。
