# upgrade-sentinel 哨兵与聚合回归纪律

## 教训
- 聚合脚本↔自检互调递归（ag-6b2c850a 评审环）：aggregate 跑 tests/*-selftest.sh、selftest A7 又跑 aggregate→无限递归。切法＝聚合脚本对子进程 `export UPGRADE_REGRESSION_ACTIVE=1`，selftest 据此跳过 A7（任何聚合上下文都带标记，直跑自检才补 A7）——后续新增聚合 runner 沿用此标记模式，勿让自检用「探测父进程」等脆判。
- 指纹写读必须同源同形（R1 ocr3＋R2-F1）：`$()` 只剥尾换行，尾 CR/尾白原样保留（旧体系不坏事是靠读侧 `.trim()` 兜底），而 `$(... | head -1)` 对**首行空行**取空→写侧永久 fail-open、哨兵提醒永不消音。对齐姿势＝写侧 `awk 'NF{print;exit}'` 取首个非空行＋参数展开外 trim；改默认指纹路径时两处（写/读）+HOME 判别三处同步。
- 并发跑聚合＝现实触发面非理论（R1 B-F2 实测 13/20 丢写）：终闸评审协议、多终端、CI 都会并发。指纹 tmp 必须 `$$` 进程唯一＋mkdir/printf/mv 链检＋失败诚实报文（fail-open 仍 exit 0，禁谎报「指纹更新」）；HOME 缺失判别用 `{ -z 覆盖 && -z HOME }` 直判，禁魔法串比对默认路径（耦合漂移＋误伤显式覆盖）。
- 插件生命周期：setup 会被宿主热重载反复调（同仓实证 23h~136 次），事件订阅面必须 controller 入 setup＋返回 cleanup abort（config-restart-nudge 同款）；模块级 Set 只解决同进程去重，兜不住订阅累积。

## 验收口径
- `bash tests/upgrade-regression.sh` 全绿且末行指纹更新＝哨兵基线健康；`bash tests/upgrade-sentinel-selftest.sh` 9 断言绿（A1-A7＋fail-open/kill switch；聚合上下文 ACTIVE=1 时 A7 跳过属正常）。
- 本次评审环一次性约束 diff ≤200 行（任务 goal 边界，非常设政策），预算内新增分支的永久断言 defer，以证据文件手工探针记录替代；后续任务若无此约束应优先补 pin。
