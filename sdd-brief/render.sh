#!/usr/bin/env bash
# sdd-brief render——Dispatch TSV(stdin: id/title/depends-on/accept/parallel-safe) → 对齐派发简表
# 列序 id/depends-on/title/parallel/accept；拓扑序（被依赖者在前）；depends-on 引用输入中不存在
# id 的行标题附 ⚠ 未满足；空输入空输出 exit 0。depends-on 形如 [n] 或 n,n（none 已由 extract 折空串）。
# 列宽按 awk length()（gawk 计字符、mawk/busybox 计字节）——CJK 标题仅近似对齐，ASCII 列精确。
set -u

awk -F'\t' '
    function pad(w,    s) { s = ""; while (length(s) < w) s = s " "; return s }
    {
        if (NF == 0) next
        gsub(/[\000-\010\012-\037\177]/, "", $0) # 剥控制字符（保 TAB 分隔）防 OSC/ANSI/CR 终端注入——计划文档不可信（终闸 R2-C-W1）
        n++
        rid[n] = $1; ttl[n] = $2; dep[n] = $3; acc[n] = $4; psv[n] = $5
        t = $3; gsub(/[][]/, "", t); gsub(/ /, "", t)
        m = split(t, dp, ",")
        for (j = 1; j <= m; j++) if (dp[j] != "") deps[n, ++dc[n]] = dp[j]
        seen[$1] = 1
    }
    END {
        if (n == 0) exit 0
        # 拓扑：逐轮收编依赖已全部出场的行（同轮保持输入序）
        do {
            prog = 0
            for (i = 1; i <= n; i++) {
                if (i in emitted) continue
                ok = 1
                for (j = 1; j <= dc[i]; j++) { k = deps[i, j]; if (!(k in done)) { ok = 0; break } }
                if (ok) { emitted[i] = 1; done[rid[i]] = 1; order[++cnt] = i; prog = 1 }
            }
        } while (prog)
        # 剩余（缺口/环）按输入序垫底：引用不存在 id 的行附 ⚠ 未满足
        for (i = 1; i <= n; i++) if (!(i in emitted)) {
            order[++cnt] = i
            for (j = 1; j <= dc[i]; j++) if (!(deps[i, j] in seen)) { ttl[i] = ttl[i] " ⚠ 未满足"; break }
        }
        h1 = "id"; h2 = "depends-on"; h3 = "title"; h4 = "parallel"; h5 = "accept"
        w1 = length(h1); w2 = length(h2); w3 = length(h3); w4 = length(h4)
        for (r = 1; r <= cnt; r++) {
            i = order[r]
            if (length(rid[i]) > w1) w1 = length(rid[i])
            if (length(dep[i]) > w2) w2 = length(dep[i])
            if (length(ttl[i]) > w3) w3 = length(ttl[i])
            if (length(psv[i]) > w4) w4 = length(psv[i])
        }
        printf "%s%s  %s%s  %s%s  %s%s  %s\n", h1, pad(w1 - length(h1)), h2, pad(w2 - length(h2)), h3, pad(w3 - length(h3)), h4, pad(w4 - length(h4)), h5
        for (r = 1; r <= cnt; r++) {
            i = order[r]
            printf "%s%s  %s%s  %s%s  %s%s  %s\n", rid[i], pad(w1 - length(rid[i])), dep[i], pad(w2 - length(dep[i])), ttl[i], pad(w3 - length(ttl[i])), psv[i], pad(w4 - length(psv[i])), acc[i]
        }
    }
'
