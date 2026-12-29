# knowledge-index

- [req-gate 需求纪律](modules/req-discipline.md) — 测试即契约（Req: <id>＋scratch 记行）/只替代不改写/合并前双绿（全量测试＋req-check）/性质形形式化验收三判据（2026-12-29 自 dotfiles 迁入）
- [worktree 铁律](modules/worktree.md) — 零容忍进 worktree/同级父目录 __wt- 铸名公式路径禁斜杠/线性历史 merge --ff-only--squash、pull --rebase；清理与守卫豁免细则（2026-12-29 自 dotfiles 迁入）
- [review-loop 评审循环](modules/review-loop.md) — 触发信号/评审矩阵/轮次预算 ≤3/绿门禁与提交推送纪律（2026-12-29 自 dotfiles 迁入）
- [review-loop 设计哲学](modules/review-loop-philosophy.md) — 信号生产消费分离/观察级归属/修复权分级/单发封印/断言锚定信号本体/盲区显式欠账（2026-12-29 自 dotfiles 迁入）
- [mcp-shell 输入压缩](modules/mcp-shell.md) — code mode 调 shell_execute 聚合过滤（argv/管道段/裸 stdout/异常分流）、rg 白名单禁令、双层安全现状（2026-12-29 自 dotfiles 迁入）
- [guards 反射注册表](modules/guards.md) — 活跃 guard 插件/harness 内建/退役三类名称-规则源-模式-豁免-部署对照与状态审计纪律（2026-12-29 自 dotfiles 迁入）
- [install.sh 变更纪律](modules/install-sh.md) — 提示输出改动须过 tests/install_sandbox.sh 全量自测；指引过滤用 [[ ]] 链勿用 case；内建 echo＋||true 守恒 0 契约
- [syntax-check 裁决器选型纪律](modules/syntax-check.md) — node --check 禁入 TS 层；tsc 臂证伪不出（无条件单文件臂）＋工程条件臂收窄放行（nearest-config＋PATH-only 信任边界）；C 降噪仅 "error:" 行裁定＋双口径指纹；夹具顺序与 host std 敏感；shfmt 臂按输出形态判 diff/工具错；biome 规则集空＋tsc 存量 exclude＋shfmt -i 4 欠账；好夹具误 FAIL 即停手
- [toolchain 工具真源](modules/toolchain.md) — 结构化检索/约束验证优先 ast-grep，纯文本用 grep，改写后必须跑测试；全局 AGENTS.md 只留策略句、本页为细则与台账单源；biome 第一档/tsc 阶梯保持 strict:false/shfmt 清欠完成三项落点；PATH-only 与 pre-commit 两信任模型边界
- [ocr-lint-rules 规则机制纪律](modules/ocr-lint-rules.md) — 层级首条命中＋项目层遮蔽全局；schema 写错静默回退内置（判层信号）；merge_system_rule 种子必须 true；仓库持文件 symlink 全局层＝持续补充
- [batch-edit 审计与归桶纪律](modules/batch-edit.md) — 内嵌模型可控 path 以输入真值折单行（全局 fold 毁合法行分隔）；成功/失败明细行靠「冒号后有无空格」区分；归桶输出封闭枚举
- [git-guard janitor 入册腿纪律](modules/git-guard.md) — 铸名器与校验腿共享判名真源（WT_NAME_RE）勿另立形状；输出标记入册三重防伪；未实证钩子面建腿必配 saw 留痕；校验型 git 调用双吞 stdout（check-ref-format 会回显规范名）；探针型测试前提显式构造禁依赖环态；L2 core/L3 adapter 拆层判据与 symlink 挂载链 realpath 解析
- [upgrade-sentinel 哨兵与聚合回归纪律](modules/upgrade-sentinel.md) — 聚合↔自检递归用 export 标记切；指纹写读同形（awk NF 首个非空行）；并发跑聚合=$$ tmp＋链检＋诚实 fail-open；setup 热重载须 cleanup abort
- [formal-verify 双臂与串行闸纪律](modules/formal-verify.md) — .py 双臂（esbmc Py 前端＋crosshair 契约）四态聚合按臂措辞；flock 单文件串行闸 fail-open 三路＋CLI 直发绕过面在案；unwinding 判据用属性类别段防回显伪造；FAIL 判定完整输出落盘 .review-loop/（noclobber 重掷 -N 不覆盖、fail-open 单行 stderr）；input() 展开爆炸 --unwind 收界；P0：合成 5/5 检出 0/3 误报、真实仓 0/5 转换失败属工具域缺口
