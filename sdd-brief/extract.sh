#!/usr/bin/env bash
# sdd-brief extract——计划文档 md → Dispatch 字段 TSV，每任务一行 id<TAB>title<TAB>depends-on<TAB>accept<TAB>parallel-safe
# depends-on none 输出空串；accept 原样保留（含管道符——字段切分只在反引号深度 0 的 " | " 上，TAB 分隔不误切）；字段值 TAB 折叠空格＋行尾 CR 剥除，保五字段 TSV 不变式；文件不可读 exit 1。
# 用法: sdd-brief/extract.sh <计划文档.md>，TSV 出 stdout。
set -u

if [ $# -ne 1 ] || [ ! -f "$1" ] || [ ! -r "$1" ]; then
    echo "sdd-brief extract: 计划文档不可读: ${1:-<未给参数>}" >&2
    exit 1
fi

awk '
    function split_pipe(s, arr,    i, c, inbt, k) {
        k = 1; inbt = 0; arr[1] = ""
        for (i = 1; i <= length(s); i++) {
            c = substr(s, i, 1)
            if (c == "`") inbt = !inbt
            if (!inbt && c == "|" && substr(s, i - 1, 1) == " " && substr(s, i + 1, 1) == " ") {
                sub(/ $/, "", arr[k])
                k++; arr[k] = ""; i++
                continue
            }
            arr[k] = arr[k] c
        }
        return k
    }
    { sub(/\r$/, "") }
    /^### Task [0-9]+:/ { title = $0; sub(/^### Task [0-9]+: */, "", title); gsub(/\t/, " ", title); next }
    /^\*\*Dispatch:\*\*/ && title != "" {
        line = $0; sub(/^\*\*Dispatch:\*\*/, "", line)
        n = split_pipe(line, seg)
        for (i = 1; i <= n; i++) {
            v = seg[i]; sub(/^ +/, "", v); gsub(/\t/, " ", v)
            if (v ~ /^id:/)                 { id = v;  sub(/^id: */, "", id) }
            else if (v ~ /^depends-on:/)    { dep = v; sub(/^depends-on: */, "", dep) }
            else if (v ~ /^accept:/)        { acc = v; sub(/^accept: */, "", acc) }
            else if (v ~ /^parallel-safe:/) { ps = v;  sub(/^parallel-safe: */, "", ps) }
        }
        if (dep == "none") dep = ""
        if (acc ~ /^`/ && acc ~ /`$/) acc = substr(acc, 2, length(acc) - 2)
        printf "%s\t%s\t%s\t%s\t%s\n", id, title, dep, acc, ps
        id = dep = acc = ps = ""
    }
' "$1"
