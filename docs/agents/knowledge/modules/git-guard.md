# git-guard janitor 入册腿纪律

## 教训
- 铸名器与校验腿必须共享判名真源（ag-6b2c781a，dispatcher 预审纠错）：goal 文本把随机后缀分隔符写成下划线 `_4hex`，而全链路判名真源 WT_NAME_RE 只认 `-4hex`——下划线形态 janitor/两校验腿全不认领。规格写作凡涉及命名/公式，先对齐仓内单一真源（wtNameOk），勿在 goal 里另立形状。
- 输出标记入册必须防伪（评审环 R1 high）：execute.after 解析 bash/shell 结果输出里的 `WT-REGISTER:<path>` 标记，输出非 authentic（cat/echo 可伪造标记行，经典注入载体）——伪路径可驱 janitor `worktree remove --force`＋`branch -D` 强删非本腿创建的 worktree。防线：只认绝对路径＋主仓父目录包含＋basename 过 wtNameOk（与其余两腿零漂移），相对/截断/出界一律不入册。
- 在「未实证触发」的钩子面上建腿必配观测（评审环 R1）：git-guard 头部④挂账 after 对 bash 面未实证触发（2026-12-09 janitor 静默失效根因），v2.8 又在该面建入册腿——saw 留痕行（命令含 wt-new 即落盘 guard-debug.log）证实/证伪派发，防静默 no-op 重演。
- 自检 mock 必须 scoped（评审环 R1 实证）：`PATH=... out="$(...)"` 赋值语句形前缀会驻留当前 shell——mock date/od 泄漏进后续用例（A3/A4/A6 全铸出 mock 值而形状断言仍绿，掩盖泄漏）。mock 挂在子 shell 内的命令前缀上：`out="$( (PATH=... cmd) 2>err )"`。
- 校验类 git 调用只认 rc 也须吞 stdout（评审环 R2 实弹）：`git check-ref-format --branch` 成功时会回显规范名——未重定向时把 wt-new -m 的铸名打了两遍，单行输出契约破（A4 行数断言才抓到；标记面 grep 首匹配对此免疫更险）。凡校验型子命令一律 `>/dev/null 2>&1`。
- jsonl 册代清必须带龄宽限（T3 实装裁决，2026-12-24）：strategy 树「恒净且分支==主干 HEAD」，无龄门槛会被他会话的空闲 sweep 在创建后数秒内删掉（新树天然满足全部清理谓词）——sweep 只处理 ts 距今 ≥10min 的行；带外已清（目录消失）只补 tombstone 不做 git 动作。
- 测试进程驱动带事件循环的插件必须显式调 cleanup（T3 v5b 卡死实证）：git-guard setup 的空闲巡检 setTimeout 链不 unref、cleanup 才 abort——bun 驱动脚本漏调 cleanup 即永不退出，selftest 整体挂死（表象是「卡在某 case 后」，真因在驱动骨架不在被测件）。
- 探针型测试前提必须显式构造，禁依赖机器环态（A1 实证，2026-12-24）：wt-strategy A8b「strategy 缺席回退」靠「本机未部署 strategy 插件」模拟探针落空——部署漂移（plugins 面 14:24 挂载）即假红，且发生在合并之后（基线全量即红）。缺缺席态用显式 `WT_STRATEGY_TS=<不存在路径>` 钉死。
- 拆层迁移的挂载链与校验时序（A1 裁决，2026-12-24）：bun/Node 默认按 realpath 解析模块——plugins 面 symlink→adapter→`../../core` 相对链落在真实路径（探针实证；`--preserve-symlinks` 仅 opt-in）；manifest A1 用 `readlink -f` 比对声明源，该命令只要求中间目录存在、末段可缺——主仓先 mkdir 空中间目录（git 不可见零内容）即让 canonical 路径在 cutover 落位前结构可解析，A1 全程绿；先重指 symlink 后合并的窗口内 opencode 重启会加载失败（git 闸暂盲），迁移须贴合并窗口。

## 验收口径
- verify 六连：git-guard-selftest／git-guard-wt-gate-selftest／wt-create-gate-selftest／wt-new-selftest／wt-strategy-selftest／git-guard-core-isolation-selftest 全绿（聚合口 tests/upgrade-regression.sh glob 自动含新件）。
- 分层（A1，2026-12-24）：git-guard/core/＝L2 纯逻辑（仅 node 内建，禁 opencode import 与 ctx/会话查询/订阅/定时器标识；dir 注入式签名 checkAdd(frag,dir,cwd)／checkCommitFace(cmd,dir,oneShot)／editGateDecide(touched,dir)；契约常量 REG_PATH/LOG_DIR 导出面），git-guard/adapters/opencode/git-guard.ts＝L3 钩子翻译（execute.before/after、tool 拦截、janitor 调度、sid→目录解析）；隔离双查＋依赖边哨由 core-isolation-selftest 机械钉住，selftest 经 GIT_GUARD_PLUGIN 缝可指向真实挂载形态回归。
- wt-new-selftest A6：output/metadata.output/content 三形状逐 sid 入册断言＋负控（无标记输出不入册）；A1 直执钉 shebang/exec-bit 契约；A1/A4/A5 形状用例读 tests/wt-name-cases.tsv 共享夹具（双生成器防漂移，改形状两 selftest 同步红）。
- wt-strategy-selftest：A1-A8 行为矩阵（编码/公式双形态铸名、sanitize 全拒、撞名重掷 WT_FAMILY_HEX 缝、remove 三态、list 自有过滤、jsonl 双向＋撕裂尾行容忍、gate 编码扩展）＋A10 回归；真机 serve 探针（basic auth `-u opencode:<pw>`＋POST/DELETE /api/worktree）实证过注册全链路，升级后重跑。
