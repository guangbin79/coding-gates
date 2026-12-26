---
name: formal-verify
description: Use ONLY when the change is high-risk C/C++/Python code (memory safety, bounds, integer overflow, concurrency, algorithm cores), the review-loop matrix flags the change for formal verification, or the user says verify/形式化验证/prove — 按需形式化验证入口（C/C++→ESBMC，Python→esbmc Py 前端＋CrossHair 双臂，bash/TS→显式 SKIP）；不用于语法 lint 层（那是 syntax-check 的面），不用于普通低风险改动。
---

按需形式化验证入口。路由按扩展名：`.c`/`.cpp`/`.cc`/`.cxx` → ESBMC；`.py` → esbmc Python 前端＋CrossHair 双臂串跑（两臂结果都出）；bash/TS 及其他扩展名 → 显式 SKIP。

## 何时用（Use ONLY when）

- 高风险 C/C++/Python 改动：内存安全、数组边界、整数溢出、并发、算法核心逻辑
- review-loop 评审矩阵命中形式化验证项
- 用户说 verify／形式化验证／prove
- 不用于：语法 lint 层（syntax-check 已覆盖）、普通低风险改动、当通用测试替代品

## 怎么跑

```bash
formal-verify <file> [file...]          # 部署名（install.sh 链接 ~/.local/bin/formal-verify）；仓内路径 bash formal-verify/opencode/formal-verify.sh
FV_TIMEOUT=300 formal-verify core.c     # FV_TIMEOUT 封顶单文件秒数，缺省 120
```

退出码：`0`=全 PASS/SKIP；`1`=存在 FAIL；`64`=无参数。

并发语义：求解器真调用经机器级排他锁（`~/.cache/formal-verify.lock`）按文件排队串行——并发验证时调用会阻塞排队，这是正常态不是卡死（前序单文件被 FV_TIMEOUT 封顶，等待有界）；SKIP 路径与缺 flock 时 fail-open 直跑不排队。

## 结果判读

| 结果 | 含义 | 下一步 |
|---|---|---|
| PASS（esbmc 臂） | 有界数学证明（验证界内），非抽样——判定行带工具与版本标识 | 可作高风险改动的强证据；验证绿不豁免测试 |
| PASS（crosshair 臂） | 策略预算内未找到反例——两臂 PASS 措辞按臂区分，不得互串 | 辅助证据；补 `pre:`/`post:` 契约可加强 |
| FAIL＋真反例 | 任一臂给出具体反例＝整体 FAIL blocker（注明臂与反例） | 拿反例修代码，重跑至绿 |
| FAIL＋超时/无裁定（C 臂专属） | 求解器超时或工具内部错误；超时≠不安全 | 调大 FV_TIMEOUT 或缩小验证范围后重跑 |
| SKIP＝未完成类（.py 双臂） | .py 臂超时或 unwinding 断言违例（展开界不足）；非安全结论，不阻断不冒充反例 | 手工 `esbmc <f> --unwind <n>` 收界、调大 FV_TIMEOUT 或缩小范围重跑 |
| SKIP＝工具域缺口/无路由臂 | 缺工具、esbmc 转换失败（rc=4/6、CONVERSION ERROR）、crosshair 无可检函数、bash/TS 无臂、目标文件不存在 | 按 stderr 提示装工具或改写可检形态；缺口只记录不入判定 |

附注：验证绿不豁免测试——形式化只覆盖写进 spec 的性质；spec 写错，工具不会知道。

## 使用语义注记

- **C/C++ 入口语义**：`main` 用具体参数调用＝只验具体执行路径；把待验函数的入参用未初始化局部变量传入＝验所有输入。单函数验证走后者（构造一层驱动 main，把目标函数入参声明为未初始化变量再调用）。
- **Python 契约语义**：CrossHair 只检带 `pre:`／`post:` 契约 docstring 的函数，无契约＝不可检（脚本对 "no checkable functions" 显式 SKIP，防假 PASS——补契约后重跑才算数）。
- **Python input() 入口 hazard**：esbmc Python 前端对 `input()` 等非确定入口在无 unwind 上限时循环展开爆炸（解析不收敛直至超时）；formal-verify.sh 与 C 臂同形态不加 `--unwind`，此类文件落 SKIP＝未完成——需手工 `esbmc <f> --unwind <n>` 收界或重构避开 `input()` 后重跑。

## 安装

- ESBMC：GitHub release v8.9 下载 esbmc-linux.zip，解压后 `ln -sf <release>/bin/esbmc ~/.local/bin/esbmc`（无 sudo）
- CrossHair：`pipx install crosshair-tool`
- install.sh formal-verify 在非豁免态（GATES_AUTO_INSTALL≠0）缺依赖会自动代装：esbmc＝pinned v8.9 release zip（约 323MB 下载）解压进 ~/.local/opt 并软链，crosshair＝pipx install；GATES_AUTO_INSTALL=0 恢复纯提示
- worker 机缺工具 fail-open：对应臂 SKIP＋stderr 一行提示，不代装、不拦截
