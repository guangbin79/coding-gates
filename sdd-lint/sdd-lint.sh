#!/usr/bin/env bash
# sdd-lint——计划文档 Dispatch 字段校验闸（SDD 分解层，校验 writing-plans 计划文档 ### Task N: 块的 **Dispatch:** 行）
# 六规则：R1 块内必有 Dispatch 行；R2 四字段齐备（id/depends-on/accept/parallel-safe）；R3 id 与任务号 N 一致；R4 depends-on 仅向后引用且 id 存在同文件（none 合法，结构无环）；R5 accept 非空（含反引号命令）；R6 parallel-safe 仅 yes|no
# 违规逐条输出 文件:行号 [Rn] 一句原因；有违规退出 1，全绿退出 0。用法: sdd-lint [文件.md ...]，无参缺省扫 docs/superpowers/plans/*.md（目录缺则提示并退出 0）
set -u

if [ $# -eq 0 ]; then
    dir=docs/superpowers/plans
    if [ ! -d "$dir" ]; then
        echo "sdd-lint: $dir 不存在，无可校验计划文档" >&2
        exit 0
    fi
    set -- "$dir"/*.md
    [ -f "$1" ] || { echo "sdd-lint: $dir 下无 .md 计划文档" >&2; exit 0; }
fi

rc=0
for f in "$@"; do
    if [ ! -f "$f" ]; then
        echo "sdd-lint: $f 不存在" >&2
        rc=1
        continue
    fi
    # 两遍扫描同文件：第一遍收任务号（R4 存在性判据，容忍乱序），第二遍逐行校验；字段按键序锚定（accept 值内管道不误切），awk 仅 POSIX 基础设施 mawk/busybox 兼容
    awk '
        FNR == NR {
            if ($0 ~ /^### Task [0-9]+:/) {
                n = $0; sub(/^### Task /, "", n); sub(/:.*/, "", n); seen[n + 0] = 1
            }
            next
        }
        /^### Task [0-9]+:/ {
            if (tid && !dis) r1()
            n = $0; sub(/^### Task /, "", n); sub(/:.*/, "", n)
            tid = n + 0; tline = FNR; dis = 0
            next
        }
        /\*\*Dispatch:\*\*/ && tid && !dis {
            dis = 1
            line = $0
            kid = find(line, 1, "id:")
            p = kid ? kid + 3 : 1
            kdep = find(line, p, "depends-on:")
            if (kdep) p = kdep + 11
            kacc = find(line, p, "accept:")
            if (kacc) p = kacc + 7
            kpar = find(line, p, "parallel-safe:")
            miss = ""
            if (!kid) miss = miss " id"
            if (!kdep) miss = miss " depends-on"
            if (!kacc) miss = miss " accept"
            if (!kpar) miss = miss " parallel-safe"
            if (miss) {
                printf "%s:%d [R2] Dispatch 行缺字段:%s\n", FILENAME, FNR, miss
                bad = 1
                next
            }
            eall = length(line) + 1
            eacc = kpar
            edep = kacc
            eid = kdep
            idv = cut(substr(line, kid + 3, eid - kid - 3))
            if (idv !~ /^[0-9]+$/) { printf "%s:%d [R3] id 非数字形态（须等于任务号 %d）\n", FILENAME, FNR, tid; bad = 1 }
            else if (idv + 0 != tid) { printf "%s:%d [R3] id %s 与任务号 %d 不一致\n", FILENAME, FNR, idv, tid; bad = 1 }
            raw = cut(substr(line, kdep + 11, edep - kdep - 11))
            gsub(/`/, "", raw); gsub(/\[/, "", raw); gsub(/\]/, "", raw)
            raw = tolower(raw)
            cnt = 0; plain = 1
            m = split(raw, toks, /[ \t,]+/)
            for (i = 1; i <= m; i++) {
                t = toks[i]
                if (t == "" || t == "none") continue
                if (t !~ /^[0-9]+$/) { printf "%s:%d [R4] depends-on 引用非数字 id：%s\n", FILENAME, FNR, t; bad = 1; plain = 0; continue }
                cnt++
                if (!((t + 0) in seen)) { printf "%s:%d [R4] depends-on 引用不存在的 id：%s\n", FILENAME, FNR, t; bad = 1 }
                else if (t + 0 >= tid) { printf "%s:%d [R4] depends-on 引用 %s（须小于自身 id %d，仅向后依赖）\n", FILENAME, FNR, t, tid; bad = 1 }
            }
            if (cnt == 0 && plain && index(raw, "none") == 0) { printf "%s:%d [R4] depends-on 为空（合法值 none 或既有 id 列表）\n", FILENAME, FNR; bad = 1 }
            accv = cut(substr(line, kacc + 7, eacc - kacc - 7))
            bare = accv; gsub(/`/, "", bare); bare = trim(bare)
            if (index(accv, "`") == 0 || bare == "") { printf "%s:%d [R5] accept 空或缺反引号命令\n", FILENAME, FNR; bad = 1 }
            parv = substr(line, kpar + 14)
            sub(/^[ \t]+/, "", parv)
            split(parv, pt, /[ \t]+/)
            if (pt[1] != "yes" && pt[1] != "no") { printf "%s:%d [R6] parallel-safe 取值非法（仅 yes|no）：%s\n", FILENAME, FNR, pt[1]; bad = 1 }
        }
        END {
            if (tid && !dis) r1()
            exit (bad ? 1 : 0)
        }
        function r1() { printf "%s:%d [R1] Task %d 缺 **Dispatch:** 行\n", FILENAME, tline, tid; bad = 1 }
        function find(s, from, key,  i) { i = index(substr(s, from), key); return i ? i + from - 1 : 0 }
        function trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
        function cut(s) { s = trim(s); sub(/\|[ \t]*$/, "", s); return trim(s) } # 剥字段尾分隔管道
    ' "$f" "$f" || rc=1
done
exit $rc
