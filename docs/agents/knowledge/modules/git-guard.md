# git-guard janitor 入册腿纪律

## 教训
- 铸名器与校验腿必须共享判名真源（ag-6b2c781a，dispatcher 预审纠错）：goal 文本把随机后缀分隔符写成下划线 `_4hex`，而全链路判名真源 WT_NAME_RE 只认 `-4hex`——下划线形态 janitor/两校验腿全不认领。规格写作凡涉及命名/公式，先对齐仓内单一真源（wtNameOk），勿在 goal 里另立形状。
- 输出标记入册必须防伪（评审环 R1 high）：execute.after 解析 bash/shell 结果输出里的 `WT-REGISTER:<path>` 标记，输出非 authentic（cat/echo 可伪造标记行，经典注入载体）——伪路径可驱 janitor `worktree remove --force`＋`branch -D` 强删非本腿创建的 worktree。防线：只认绝对路径＋主仓父目录包含＋basename 过 wtNameOk（与其余两腿零漂移），相对/截断/出界一律不入册。
- 在「未实证触发」的钩子面上建腿必配观测（评审环 R1）：git-guard 头部④挂账 after 对 bash 面未实证触发（2026-12-09 janitor 静默失效根因），v2.8 又在该面建入册腿——saw 留痕行（命令含 wt-new 即落盘 guard-debug.log）证实/证伪派发，防静默 no-op 重演。
- 自检 mock 必须 scoped（评审环 R1 实证）：`PATH=... out="$(...)"` 赋值语句形前缀会驻留当前 shell——mock date/od 泄漏进后续用例（A3/A4/A6 全铸出 mock 值而形状断言仍绿，掩盖泄漏）。mock 挂在子 shell 内的命令前缀上：`out="$( (PATH=... cmd) 2>err )"`。
- 校验类 git 调用只认 rc 也须吞 stdout（评审环 R2 实弹）：`git check-ref-format --branch` 成功时会回显规范名——未重定向时把 wt-new -m 的铸名打了两遍，单行输出契约破（A4 行数断言才抓到；标记面 grep 首匹配对此免疫更险）。凡校验型子命令一律 `>/dev/null 2>&1`。

## 验收口径
- verify 四连：git-guard-selftest／git-guard-wt-gate-selftest／wt-create-gate-selftest／wt-new-selftest 全绿。
- wt-new-selftest A6：output/metadata.output/content 三形状逐 sid 入册断言＋负控（无标记输出不入册）；A1 直执钉 shebang/exec-bit 契约。
