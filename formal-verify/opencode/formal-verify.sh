#!/usr/bin/env bash
# formal-verify.sh — 按需形式化验证入口（按扩展名路由）
# 路由：.c/.cpp/.cc/.cxx → ESBMC（timeout FV_TIMEOUT esbmc <f> --timeout FV_TIMEOUT；
#       展开断言默认生成——ESBMC 无 --unwinding-assertions 旗标，勿加）
#       .py → 双臂串跑：esbmc Python 前端（与 C 臂同形态，不加 --unwind 上限）＋ CrossHair（timeout FV_TIMEOUT crosshair check <f>）
#       .sh/.ts/.mts/.cts 及其他扩展名 → SKIP（bash/TS 无生产级形式化工具）；
#       资源闸：两臂均经 prlimit 封虚拟内存（缺省 esbmc 4G／crosshair 4G，FV_ESBMC_AS_MB/FV_XH_AS_MB 可调）——
#       2026-12-25/26 实证 esbmc 单实例 15-17GB 双双触发内核 OOM 连坐 opencode serve 多轮重启；
#       超限＝工具异常退出→FAIL 工具错／未完成类，宁可任务自死不连坐全机
#       2026-12-27 再实证：10G 闸内 fork 子进程页表分配失败仍触发系统级 OOM（31G 共租机杀 tmux-spawn opencode）
#       →缺省调紧 4G（按本脚本实际负载定标，P0 摸底单样例 <1G；HXNavigation 级大核走自有 harness 不经此，例外旋钮临时抬）
#       2026-12-27 三层总额闸：esbmc/crosshair 另包 systemd-run --user --scope --slice=fw-mem.slice 前缀（unit 经 install.sh 部署，MemoryMax=20G
#       ——12-27 实证多会话叠加单进程闸不限总额：fork 页表分配失败触发系统级 OOM；切片超限 memcg OOM 死在切片内＝受控 FAIL，整机不死；
#       systemd-run/用户 bus/slice 缺一即拆前缀直跑保留 prlimit 层＋stderr 一行提示，切片层缺位不 brick 正常路径 fail-open）
#       目标文件不存在 → SKIP（写后即删竞态，fail-open）
# 判定（C 臂，按列举顺序短路；裁定行整行锚定——防被验文件经 esbmc 回显注入裁定串：
#   trace/诊断回显行恒带 file:line 等前缀非独占整行，独占整行裁定只有 esbmc 自己打；FAIL 判定前置，
#   两裁定并存按 FAIL fail-closed）："VERIFICATION FAILED" 独行→FAIL 附输出尾 25 行；
#   "VERIFICATION SUCCESSFUL" 独行→PASS；
#   coreutils timeout rc=124 或 esbmc --timeout 内部到期（无裁定行且输出含 "Timed out"，8.9.0 实证形态
#   "ERROR: Timed out"）→FAIL 超时（注明超时≠不安全）；其余 rc→FAIL 工具错附输出头 10 行（不冒充验证结论）。
# 判定（Py 双臂聚合；esbmc 臂 FAIL 仅真反例、crosshair 旧码工具错腿保留 FAIL fail-closed；超时/unwinding＝未完成类不阻断，SKIP 不计 FAIL，退出码不变）：
#   esbmc 臂（判定行带工具与版本标识，版本从输出尾提取）："VERIFICATION FAILED" 独行且 Results 属性类别段
#   全为 unwinding→SKIP 未完成（展开界不足，非安全结论）。类别段判据＝esbmc 属性 ID <name>.<class>.<n>
#   的 <class> 段——防被验文件经 assert 消息回显伪造 "unwinding assertion" 子串把真反例降级成未完成
#   （评审环 C 册 critical 修正；回显注入只能增行不能删真行：非 unwinding 类别在场或 Results 解析扑空
#   均 FAIL fail-closed）；其余 "VERIFICATION FAILED" 独行→FAIL 真反例
#   blocker 附尾 25 行；"VERIFICATION SUCCESSFUL" 独行→PASS「有界数学证明（验证界内）」；rc=124/137 或输出含
#   "Timed out"→SKIP 未完成（input() 等非确定入口无 unwind 上限会展开爆炸）；rc=125→FAIL 工具错（FV_TIMEOUT
#   非法值 timeout 拒跑＝配置错，fail-closed 对齐 C 臂既有合同）；rc=4/6 或 "CONVERSION ERROR"→
#   SKIP 转换失败＝工具域缺口；其余→SKIP 无裁定（不冒充验证结论）；SUCCESSFUL 且 "Generated 0 VCC"＝零
#   可验性质，不冒充数学证明→SKIP（防假 PASS，补 assert 后重跑）。
#   crosshair 臂：rc=124/137→SKIP 未完成；rc=0 且输出含 "no checkable functions"→SKIP（提示补
#   pre:/post: 契约 docstring——防假 PASS）；rc=0→PASS「策略预算内未找到反例」；rc≠0 且输出含 "Could not
#   import your code"→SKIP 无法加载（加载即崩未产出验证结论，不冒充反例，缺陷信号随输出可见）；其余 rc→
#   FAIL 附尾 25 行（反例输入在 error 行内）。两臂 PASS 措辞按臂区分，不得混用。
# 退出码：0=全 PASS/SKIP；1=存在 FAIL；64=无参数。
# FAIL 落盘：凡 FAIL 判定完整输出写 <cwd>/.review-loop/formal-verify-<basename>-<epoch秒>.log（判定输出附「完整输出: <path>」；落盘失败 fail-open 仅 stderr 一行；PASS/SKIP 零写入）。
# 总开关：FV_DISABLE=1（严格字面比对）→全部传入文件带原因 SKIP、rc=0（急停/机器策略面；诚实 SKIP——判定行注明开关名可 grep 追溯，非静默降级）。
# 用法：formal-verify.sh <file> [file...]；FV_TIMEOUT 封顶单文件秒数，缺省 120。
set -u

FV_TIMEOUT="${FV_TIMEOUT:-120}"
case "$FV_TIMEOUT" in *[!0-9]*) ;; 0) FV_TIMEOUT=120 ;; esac # coreutils timeout 0=不设超时：0 落回缺省防静默禁封顶；非数字保持透传（timeout rc125→工具错 FAIL fail-closed）
FV_ESBMC_AS_MB="${FV_ESBMC_AS_MB:-4096}"
case "$FV_ESBMC_AS_MB" in *[!0-9]* | '') FV_ESBMC_AS_MB=4096 ;; esac # 同上防静默禁封顶：非法值落回缺省
[ "${#FV_ESBMC_AS_MB}" -ge 13 ] && FV_ESBMC_AS_MB=4096               # ≥13 位纯数字落回缺省（2^63/2^20=2^43 已 13 位；MB×2^20 溢出 int64 回绕负值＝prlimit 静默无闸）
FV_XH_AS_MB="${FV_XH_AS_MB:-4096}"
case "$FV_XH_AS_MB" in *[!0-9]* | '') FV_XH_AS_MB=4096 ;; esac
[ "${#FV_XH_AS_MB}" -ge 13 ] && FV_XH_AS_MB=4096 # 同上：≥13 位溢出区落回缺省
FAILED_ANY=0

note() { printf '%s\n' "$*"; }

if [ $# -eq 0 ]; then # 参数检查置于总开关与资源闸探测之前：无参数 rc=64 语义保持，且不做任何闸探测
    note "usage: formal-verify.sh <file> [file...]" >&2
    note "路由: .c/.cpp/.cc/.cxx→ESBMC、.py→esbmc Py 前端＋CrossHair 双臂、bash/TS→SKIP；FV_TIMEOUT 缺省 120s" >&2
    note "退出码: 0=全 PASS/SKIP、1=存在 FAIL、64=无参数" >&2
    exit 64
fi

if [ "${FV_DISABLE-}" = "1" ]; then # 总开关急停（严格字面比对）：全部传入文件带原因 SKIP、rc=0；位于资源闸探测/串行锁/工具探测之前＝关闭态零排队零探测
    for f in "$@"; do
        note "SKIP: $f — 形式化验证总开关关闭（FV_DISABLE=1）"
    done
    exit 0
fi

if command -v prlimit >/dev/null 2>&1; then # 资源闸前缀（flock 只能 exec 真二进制→闸做成命令前缀而非函数）：prlimit 缺失＝空前缀裸跑留痕不 brick（沙箱/极简 PATH 面）
    FV_ESBMC_CAP=(prlimit --as=$((10#$FV_ESBMC_AS_MB * 1024 * 1024))) # 10# 十进制归一：剥前导零防八进制误判/算术错致 cap 数组静默空＝裸跑（家法先例 bin/ocr-queued 2dcf87c）
    FV_XH_CAP=(prlimit --as=$((10#$FV_XH_AS_MB * 1024 * 1024)))       # 同上 10# 十进制归一
else
    FV_ESBMC_CAP=()
    FV_XH_CAP=()
    note "WARN: prlimit 缺失——本次无内存闸裸跑（OOM 连坐风险回归；util-linux 在位即自愈）"
fi

# 切片总额闸前缀（三层内存治理第 2 层：prlimit 限单进程 4G，切片限所有求解器执行叠加 20G）：探测一次性做在脚本头——
# systemd-run/用户 bus/slice 缺一即空前缀直跑（保留 prlimit 闸）＋stderr 一行提示，切片层缺位不 brick 正常路径（fail-open 同 prlimit 臂）；
# unit 经 install.sh formal-verify 分支部署（formal-verify/fw-mem.slice→~/.config/systemd/user cp 落盘＋daemon-reload＋--runtime set-property）
if command -v systemd-run >/dev/null 2>&1 &&
    systemctl --user cat fw-mem.slice >/dev/null 2>&1 &&
    systemd-run -q --user --scope --slice=fw-mem.slice true >/dev/null 2>&1; then # 端到端试跑：须与运行期前缀同形（含 -q——-q 自 v236 才有，cat/scope 更早已在：不同形则旧 systemd 探测过运行期 invalid option＝brick）；cat 可读≠scope 可建（cgroup delegation 被沙箱收走/bus 断连时 cat 成 run 败→每次调用 rc=1 落 FAIL＝brick）——试跑败即拆前缀退化 prlimit 单层
    FV_SLICE=(systemd-run -q --user --scope --slice=fw-mem.slice)                 # -q 静「Running scope as unit」横幅：防其经 2>&1 入捕获成为 head -10 诊断窗/FAIL dump 首行挤掉真实诊断
else
    FV_SLICE=()
    note "WARN: fw-mem.slice 切片闸不可用（systemd-run/用户 bus/slice 缺一或端到端试跑败即拆前缀）——本次仅 prlimit 单层裸跑（多会话叠加总额连坐风险回归；缺一者 ./install.sh formal-verify 部署后自愈；试跑败请查 cgroup delegation/用户 bus，重装不自愈）" >&2
fi

# 机器级串行：求解器真调用经全局单文件排他锁排队（对齐 ocr-queue-gate：缺 flock/建目录失败/锁文件不可建 fail-open 直跑）；
# 粒度=单文件——锁只围工具调用，跨项目多文件调用在文件边界交错不饿死；持有者被 FV_TIMEOUT＋scope 创建 RPC 窗口封顶，等待有界
# （切片前缀在 timeout 外：systemd-run 的 StartTransientUnit dbus RPC 发生在 timeout 起跳前，用户 manager 无响应时 sd-bus 方法超时 ~25s 内锁不释放——有界但非 FV_TIMEOUT 单值封顶）
# （timeout -k 防无视 TERM 的休眠求解器无限持锁——KILL 路 rc=137：C 臂落工具错臂、Py 臂并入超时臂（不冒充验证结论），正常 TERM 路 rc=124 不变；
#   flock -o 关子进程锁 fd 继承——孤儿求解器不再延锁）
LOCK_FILE="${XDG_CACHE_HOME:-${HOME:+$HOME/.cache}}/formal-verify.lock" # 后缀在括号外＝XDG/HOME 两分支同享；双缺→"/formal-verify.lock"→dirname 空 mkdir 必败→全 uid 一致 fail-open
run_locked() {
    if command -v flock >/dev/null 2>&1 &&
        mkdir -p -- "${LOCK_FILE%/*}" 2>/dev/null &&
        { [ -w "$LOCK_FILE" ] || : >"$LOCK_FILE"; } 2>/dev/null; then
        flock -o -x "$LOCK_FILE" "$@"
    else
        "$@"
    fi
}

# FAIL 落盘助手：完整输出写 .review-loop/formal-verify-<basename>-<epoch秒>.log（仅 FAIL 判定后调用——PASS/SKIP 不调用＝零写入；
# 同名在场加 -N 后缀重掷防覆盖；落盘失败 fail-open：仅 stderr 一行提示，不阻断判定与退出码）
fv_dump() {
    local f="$1" out="$2" base p i=1
    f="${f##*/}"                         # basename：目录段剥离封死路径穿越
    f="${f//[[:cntrl:]]/?}"              # 控制字符剥除：LF/CR/ANSI 进日志路径与 stdout 提示行可碎行伪造行首判定前缀（C 册 F1）
    f="${f:0:48}"                        # basename 分量截 48＝字节安全上界：${f:N:M} 多字节 locale 按字符计，64×4B(UTF-8)=256B＋前缀/epoch/.log/-N 余量≈288B 超 NAME_MAX(255)→ENAMETOOLONG 恒败退化 WARN（B 册 F2＋轮2 ocr）；48×4B+32B=224B≤255 封死该路径；截断段撞名由下方 noclobber 重掷兜底
    mkdir -p -- .review-loop 2>/dev/null # 行内理由：fail-open——mkdir 失败＝后续 open 恒败，真实根因（占位普通文件 ENOTDIR/EACCES）由下方 64 连败 WARN 兜底呈现
    base=".review-loop/formal-verify-$f-$(date +%s)"
    p="$base.log"
    until (
        set -o noclobber
        printf '%s\n' "$out" >"$p"
    ) 2>/dev/null; do # noclobber 原子独占开：并发同秒撞名即失败重掷，后写者不再截断先写者（B 册 F1 64 路实证丢内容）；shell 层重定向诊断随子壳 stderr 整体压（A 册 F1）
        p="$base-$((i++)).log"
        [ "$i" -gt 64 ] && {
            note "WARN: FAIL 完整输出落盘失败（.review-loop 不可写或 basename 超长，完整输出未保留）" >&2; return
        } # 重掷有界：环境性失败（ENOTDIR/EACCES/超长余量）64 连败即弃，fail-open 不阻断判定
    done
    note "完整输出: $p"
}

verify_one() {
    local f="$1" out rc ext ver tag cls
    case "$f" in -*) f="./$f" ;; esac # 相对名以-开头补 ./：防被工具当旗标解析
    case "$f" in
    *.*) ext="${f##*.}" ;;
    *) ext="" ;; # 无点＝无扩展名：防裸名恰为 py/c 等的整串当扩展名误入工具臂
    esac
    case "$ext" in
    c | cpp | cc | cxx)
        if ! command -v esbmc >/dev/null 2>&1; then
            note "SKIP: $f — esbmc 未安装（ESBMC GitHub release v8.9 esbmc-linux.zip 解压后 ln -sf release/bin/esbmc 进 ~/.local/bin）"
            return
        fi
        out="$(run_locked ${FV_SLICE[@]+"${FV_SLICE[@]}"} ${FV_ESBMC_CAP[@]+"${FV_ESBMC_CAP[@]}"} timeout -k 10 "$FV_TIMEOUT" esbmc "$f" --timeout "$FV_TIMEOUT" 2>&1)"
        rc=$?
        if printf '%s\n' "$out" | grep -qE '^[[:space:]]*VERIFICATION FAILED[[:space:]]*$'; then
            FAILED_ANY=1
            note "FAIL: $f — ESBMC 验证失败（反例见下，修代码后重跑）："
            fv_dump "$f" "$out"
            printf '%s\n' "$out" | tail -25
        elif printf '%s\n' "$out" | grep -qE '^[[:space:]]*VERIFICATION SUCCESSFUL[[:space:]]*$'; then
            note "PASS: $f — ESBMC 形式化验证通过（验证界内数学证明，非抽样）"
        elif [ "$rc" -eq 124 ] || printf '%s\n' "$out" | grep -qi "timed out"; then
            FAILED_ANY=1
            note "FAIL: $f — 超时（FV_TIMEOUT=${FV_TIMEOUT}s；超时≠不安全：可调大 FV_TIMEOUT 或缩小验证范围后重跑）"
            fv_dump "$f" "$out"
        else
            FAILED_ANY=1
            note "FAIL: $f — ESBMC 工具错误（rc=$rc，非验证结论，不冒充形式化裁定；rc=137／输出含 ENOMEM 的 fork 页表分配失败形态可能触及 fw-mem.slice 切片总额 20G——多会话叠加受控 FAIL 死在切片内，整机不受累）："
            fv_dump "$f" "$out"
            printf '%s\n' "$out" | head -10
        fi
        ;;
    py) # 双臂：esbmc Python 前端（与 C 臂同形态，不加 --unwind 上限）＋crosshair 契约臂；聚合＝任一臂真反例→FAIL，超时/unwinding＝未完成类不阻断，转换失败＝工具域缺口 SKIP
        if command -v esbmc >/dev/null 2>&1; then
            out="$(run_locked ${FV_SLICE[@]+"${FV_SLICE[@]}"} ${FV_ESBMC_CAP[@]+"${FV_ESBMC_CAP[@]}"} timeout -k 10 "$FV_TIMEOUT" esbmc "$f" --timeout "$FV_TIMEOUT" 2>&1)"
            rc=$?
            ver="$(printf '%s\n' "$out" | grep -ioE 'esbmc version [0-9][0-9.]*' | tail -1 | grep -oE '[0-9][0-9.]*')" # 版本取自输出尾，缺省裸名
            tag="esbmc${ver:+($ver)}"
            if printf '%s\n' "$out" | grep -qE '^[[:space:]]*VERIFICATION FAILED[[:space:]]*$'; then
                cls="$(printf '%s\n' "$out" | grep -oE 'FAILED[[:space:]]+\[[^][]+\]' | sed -E 's/.*\.([[:alnum:]_]+)\.[0-9]+\]$/\1/')" # 属性类别段；子串判据可被回显伪造（C 册 critical）——非 unwinding 类别在场或解析扑空均 FAIL fail-closed
                if [ -z "$cls" ] || printf '%s\n' "$cls" | grep -qv '^unwinding$'; then
                    FAILED_ANY=1
                    note "FAIL: $f — $tag 验证失败（真反例 blocker，修代码后重跑）："
                    fv_dump "$f" "$out"
                    printf '%s\n' "$out" | tail -25
                else
                    note "SKIP: $f — $tag unwinding 断言违例＝验证未完成（非安全结论不阻断；可加 --unwind 或缩小验证范围后重跑）"
                fi
            elif printf '%s\n' "$out" | grep -qE '^[[:space:]]*VERIFICATION SUCCESSFUL[[:space:]]*$'; then
                if printf '%s\n' "$out" | grep -q "Generated 0 VCC"; then # 零性质 SUCCESSFUL＝没验任何东西（B-R2 F1 vacuous PASS）
                    note "SKIP: $f — $tag 零可验性质（无 assert 性质存活，不冒充数学证明——防假 PASS，补 assert 后重跑）"
                else
                    note "PASS: $f — $tag 有界数学证明（验证界内）"
                fi
            elif [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ] || printf '%s\n' "$out" | grep -qi "timed out"; then # 137=KILL 路/OOM：归未完成，不冒充验证结论
                note "SKIP: $f — $tag 超时＝验证未完成（非安全结论不阻断；input() 等非确定入口无 unwind 上限会展开爆炸，可加 --unwind 或缩小验证范围后重跑）"
            elif [ "$rc" -eq 125 ]; then # FV_TIMEOUT 非法值 timeout 拒跑＝配置错，fail-closed 对齐 C 臂既有合同（B-R2 F2）
                FAILED_ANY=1
                note "FAIL: $f — $tag 工具错误（rc=125，非验证结论——FV_TIMEOUT 非法值致 timeout 拒跑，fail-closed）："
                fv_dump "$f" "$out"
                printf '%s\n' "$out" | head -10
            elif [ "$rc" -eq 4 ] || [ "$rc" -eq 6 ] || printf '%s\n' "$out" | grep -qi "conversion error"; then
                note "SKIP: $f — $tag 转换失败＝工具域缺口（rc=$rc，不冒充验证结论）："
                printf '%s\n' "$out" | head -10
            else
                note "SKIP: $f — $tag 无裁定＝工具域缺口（rc=$rc，不冒充验证结论）："
                printf '%s\n' "$out" | head -10
            fi
        else
            note "SKIP: $f — esbmc 未安装（Python 前端臂跳过；ESBMC GitHub release v8.9 esbmc-linux.zip 解压后 ln -sf release/bin/esbmc 进 ~/.local/bin）"
        fi
        if command -v crosshair >/dev/null 2>&1; then
            out="$(run_locked ${FV_SLICE[@]+"${FV_SLICE[@]}"} ${FV_XH_CAP[@]+"${FV_XH_CAP[@]}"} timeout -k 10 "$FV_TIMEOUT" crosshair check "$f" 2>&1)"
            rc=$?
            if [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ]; then # 137=timeout -k KILL 路（求解器无视 TERM）或 OOM 击杀：归未完成，不冒充验证结论
                note "SKIP: $f — crosshair 超时＝验证未完成（非安全结论不阻断；可调大 FV_TIMEOUT 或缩小验证范围后重跑）"
            elif [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q "no checkable functions"; then
                note "SKIP: $f — 无可检函数：函数需 pre:/post: 契约 docstring 才可检，补契约后重跑（防假 PASS）"
            elif [ "$rc" -eq 0 ]; then
                note "PASS: $f — crosshair 策略预算内未找到反例"
            elif printf '%s\n' "$out" | grep -q "Could not import your code"; then # 模块加载即崩＝无可检证据未产出验证结论，不冒充反例（verify 门 A4）；缺陷信号随输出可见
                note "SKIP: $f — crosshair 无法加载模块＝无可检证据（加载即崩，不冒充反例；缺陷信号见下）："
                printf '%s\n' "$out" | head -10
            else
                FAILED_ANY=1
                note "FAIL: $f — crosshair 验证失败（反例输入在 error 行内，修代码后重跑）："
                fv_dump "$f" "$out"
                printf '%s\n' "$out" | tail -25
            fi
        else
            note "SKIP: $f — crosshair 未安装（pipx install crosshair-tool）"
        fi
        ;;
    sh | ts | mts | cts)
        note "SKIP: $f — bash/TS 无生产级形式化验证工具；安全关键逻辑建议迁 Python/C"
        ;;
    *)
        note "SKIP: $f — ${ext:+扩展名 .$ext }不在形式化验证路由内（支持 .c/.cpp/.cc/.cxx/.py）"
        ;;
    esac
}

for f in "$@"; do
    if [ ! -f "$f" ]; then
        note "SKIP: $f — 目标文件不存在（写后即删竞态，fail-open）"
        continue
    fi
    verify_one "$f"
done

[ "$FAILED_ANY" -eq 0 ] || exit 1
exit 0
