# formal-verify 双臂与串行闸纪律

来源：ag-6b2f6a64-ffdbe2（flock 串行闸，merged@07e1efe）＋ag-6b2f7b05-3b56f2（.py 双臂，merged@52c7c8f），main 9b435e1..52c7c8f。

## 路由与双臂语义
- 按扩展名路由：`.c/.cpp/.cc/.cxx`→ESBMC；`.py`→双臂串跑（esbmc Py 前端＋CrossHair，两臂结果都出）；bash/TS 及其他→显式 SKIP；目标文件不存在→SKIP（写后即删竞态，fail-open）。
- 双臂分工：esbmc Py 前端免契约 assert/属性驱动（与 C 臂同形态，不加 --unwind 上限）；CrossHair 只检带 `pre:`/`post:` 契约 docstring 的函数，无契约＝「no checkable functions」SKIP——补契约后重跑才算数。

## 串行闸设计（对齐 ocr-queue-gate 语义，形态是 bash 内直 flock）
- 求解器真调用经排他锁排队：锁文件 `${XDG_CACHE_HOME:-${HOME:+$HOME/.cache}}/formal-verify.lock`（uid 级单文件，HOME 须 `${HOME:+…}` 守卫——set -u 下 HOME unset 裸写即 unbound variable），粒度＝单文件——锁只围工具调用，跨项目多文件调用在文件边界交错不饿死。
- fail-open 三路（任一败即直跑不排队，退出码与输出不变）：缺 flock、锁父目录建不了、锁文件不可建不可写。锁路径双缺兜底（XDG/HOME 都空）→"/formal-verify.lock"→dirname 空 mkdir 必败→全 uid 一致 fail-open，不会误锁根文件。
- 排队无限等但有界：持有者单文件被 FV_TIMEOUT 封顶；`timeout -k 10` 防 sleep 求解器无视 TERM 无限持锁——KILL 路 rc=137（C 臂落工具错、Py 臂并入超时＝未完成），TERM 路 rc=124 不变；`flock -o` 防子进程继承锁 fd（孤儿求解器不再延锁）。
- 锁不改判定语义：rc 0/1/64、四类判定行文案全部不变。
- 已知绕过面：闸只包住 formal-verify.sh 入口——手工直调 `esbmc <f> --unwind <n>`／`crosshair check`（SKILL.md 建议的手工收界重跑正是这条路）不经锁排队，可能与排队中的调用并发撞内存峰值；属记录在案的接受缺口，勿当闸失效误报。
- ocr CLI 直发评审同类绕过面已收窄：detached 评审经 `ocr-queued` 启动器发射（bin/ocr-queued.sh，./install.sh ocr-queued 链入 ~/.local/bin）——与 ocr-queue-gate 同锁 ~/.opencodereview/review.lock 串行＋.ocr-queue-wait 心跳（OCR_QUEUE_HEARTBEAT_MS），绕过面收窄为「未用启动器的裸调 ocr」。

## 内存闸（prlimit）与共租安全
- 三层内存治理（2026-12-27，ag-6b31098a）：单进程 prlimit 4G（限单个求解器地址空间，防单进程失控）→ fw-mem.slice 切片总额 ⅔×MemTotal（2026-12-28，ag-6b318aee：部署时按目标机 /proc/meminfo 自动推导写进 unit，GATES_FV_SLICE_MB 纯数字可覆盖；MemorySwapMax=4G——所有求解器执行经 `systemd-run --user --scope --slice=fw-mem.slice` 进同一切片，多会话叠加超限 memcg OOM 死在切片内＝受控 FAIL 工具错、整机不死；12-27 fork 页表分配失败连坐 OOM 的对策）→ 整机 MemTotal（共租物理硬顶，最后一道不可越的墙）。脚本侧 fail-open：systemd-run/用户 bus/slice 缺一即拆前缀直跑（保留 prlimit 层）＋stderr 一行提示，勿让切片层 brick 正常路径；部署经 `./install.sh formal-verify`（unit cp 落盘 ~/.config/systemd/user＋daemon-reload＋--runtime set-property 即时生效——持久权威恒为 unit 文件，改限额改 unit 重跑安装即生效；异源 unit 在场跳过不覆盖；GATES_AUTO_INSTALL=0 豁免），回滚＝rm unit＋daemon-reload。
- 两臂均经 prlimit 封虚拟内存：缺省 esbmc 4G／crosshair 4G（FV_ESBMC_AS_MB/FV_XH_AS_MB 可调，非法值/≥13 位纯数字落回缺省——MB×2^20 溢出 int64 回绕负值＝prlimit 静默无闸）；超限＝工具异常退出按臂走既有分支（C 臂 FAIL 工具错、Py esbmc 臂 SKIP 未完成/无裁定、crosshair 封顶失败落 FAIL），判定语义与退出码零变化。
- 共租安全数学（比例式，随机器内存自适应）：slice＝⅔×MemTotal，安全线＝slice＋常驻（worker 会话叠加＋silicon-memory 常驻＋桌面 ~4G）< MemTotal，即 ⅔×total＋常驻 < total，≥12G 内存机器天然成立。示例两档：31G 机 slice≈21G、16G 机≈10G。单进程 prlimit 缺省 4G 与机器无关（单进程工作负载定标）；旧缺省 10G 三并发 34G 已越 31G 线——2026-12-27 实证 10G 闸内 fork 子进程页表分配失败触发内核 OOM 杀 tmux-spawn opencode。
- 大核例外（HXNavigation 级实测 ~18G）跑在自有 harness（20G 闸）不经本脚本；确需本脚本验大核时 FV_ESBMC_AS_MB=18000 临时抬，抬前先算共租安全线。

## 判定四态与聚合
- 四态：PASS／FAIL 真反例（blocker）／FAIL 超时或工具错（C 臂）／SKIP（未完成类＋工具域缺口，不计 FAIL）。退出码 0=全 PASS/SKIP、1=存在 FAIL、64=无参数。
- FAIL 落盘：凡 FAIL 判定（真反例/超时/工具错）完整工具输出写 <cwd>/.review-loop/formal-verify-<basename≤48字符>-<epoch秒>.log，FAIL 输出附「完整输出: <path>」——多文件 FAIL 各自成文件、同名/并发撞名经 noclobber 原子开失败重掷 -N 后缀不覆盖；落盘失败（目录不可写等）fail-open 仅 stderr 一行不阻断判定；PASS/SKIP 零写入（ag-6b30f39d）。
- Py 双臂聚合：任一臂真反例（uncaught exception/属性反例）→整体 FAIL 注明臂与反例；unwinding 断言违例→未完成类不阻断（同超时口径）；esbmc 转换失败（rc=4/6、CONVERSION ERROR）→该臂 SKIP 记工具域缺口；跑了验证的臂全 PASS→整体 PASS。
- PASS 措辞按臂，不得混用：esbmc＝「有界数学证明（验证界内）」；crosshair＝「策略预算内未找到反例」。
- 防假 PASS 两闸：esbmc SUCCESSFUL 且「Generated 0 VCC」＝零可验性质不冒充数学证明→SKIP；crosshair「no checkable functions」→SKIP。
- fail-closed 保留腿：rc=125（FV_TIMEOUT 非法值 timeout 拒跑＝配置错）→FAIL；crosshair rc≠0 且非「Could not import your code」→FAIL 附尾 25 行（反例输入在 error 行内）；「Could not import your code」＝加载即崩未产出验证结论→SKIP 不冒充反例，缺陷信号随输出可见。
- 裁定行整行锚定防回显注入：trace/诊断回显恒带 file:line 前缀非独占整行，独占整行裁定只有工具自己打；FAIL 判定前置，两裁定并存按 FAIL fail-closed。
- unwinding 判据用属性类别段而非子串（评审环 C 册 critical）：esbmc 属性 ID 形如 `<name>.<class>.<n>`，取 Results 段 `<class>` 判是否全 unwinding——被验文件经 assert 消息回显可伪造「unwinding assertion」子串把真反例降级成未完成；类别段判据下回显注入只能增行不能删真行：非 unwinding 类别在场或 Results 解析扑空均 FAIL fail-closed。

## 总开关 FV_DISABLE（诚实 SKIP，ag-6b31a6ee）
- 用途＝急停与机器策略面：`FV_DISABLE=1`（严格字面比对，未设/其他值零影响）时全部传入文件输出 `SKIP: <file> — 形式化验证总开关关闭（FV_DISABLE=1）`、rc=0；参数检查（无参数 rc=64）之后、资源闸探测/串行锁/工具探测之前退出——关闭态零排队零探测。
- 诚实 SKIP 非静默降级：判定行注明开关名 FV_DISABLE＝证据可见可挑战（grep 可追溯是谁关的）；静默无闸是 2026-12-26~28 治理链封杀的死类，严禁改成无输出直通。
- 矩阵条件行交互：评审环矩阵照常逐行执行，每行拿到的是带开关原因的 SKIP（非 PASS）——关闭态下矩阵不空转也不产生假绿；重开开关重跑即恢复真判定。

## 入口语义与坑
- C/C++：`main` 用具体参数调用＝只验具体执行路径；入参用未初始化局部变量传入＝验所有输入（单函数验证构造一层驱动 main）。
- `input()` 爆炸坑：esbmc Py 前端对 `input()` 等非确定入口无 unwind 上限时循环展开爆炸（解析不收敛直至超时）→落 SKIP＝未完成；对策＝手工 `esbmc <f> --unwind <n>` 收界（实证 --unwind 10 出真判定）或重构避开 input()。`nondet_list()` 原语可用（构造非确定列表输入）。
- ESBMC 无 `--unwinding-assertions` 旗标（展开断言默认生成），勿加。
- esbmc 版本标识从输出尾提取（`esbmc version X.Y.Z`），判定行带工具＋版本，双臂可溯源。

## P0 摸底数字（2026-12-26，16 样例）
- 注入 bug 检出 5/5、误报 0/3、单样例约 400ms——合成样例层可用。
- 真实仓 0/5 全转换失败＝工具域缺口非验证失败（两类根因：未类型化接收者链 rc=6；open() 模型白名单 rc=4）——对真实仓 Py 代码别期待开箱即验，转换失败记 SKIP 属预期行为。

## 验收口径
- 串行闸 verify：shellcheck 绿＋SKIP 不等锁（elapsed≤2s）＋持锁 sleep 3 时后续 .c 调用排队等满（elapsed≥3 且 PASS）＋rc64；见 ag-6b2f6a64 verify 命令。
- 双臂 verify：注入 bug .py→rc=1 含 ZeroDivisionError；干净 .py→「有界」＋esbmc 版本标识；契约 .py→「预算内」；open() 转换失败→rc=0 含 SKIP；.c→PASS；无参数→rc64；见 ag-6b2f7b05 verify 命令。
- 自检：`tests/formal-verify-selftest.sh`＝39/39（2026-12-31 实测 pass=39 fail=0；锁后缀回归/py 137 归超时/自检补例等六轮评审环加固，另含 verify 门 A4）。
- 切片闸 verify（ag-6b31098a）：shellcheck＋脚本含 fw-mem.slice/systemd-run＋知识页含「三层」＋trivial .c 端到端 PASS（前缀复合不 brick 正常路径）；见 ag-6b31098a-7a179d verify 命令。
