#!/usr/bin/env bash
# sdd-brief——计划文档 md → 派发简表（extract | render）；--tsv 直通 extract TSV 输出。
# 用法: sdd-brief [--tsv] <计划文档.md>
set -u -o pipefail
HERE=$(cd "$(dirname "$(readlink -f "$0")")" && pwd) # 部署态经 $BIN symlink 调用，须自解析定位同仓兄弟脚本

tsv=0
if [ "${1:-}" = "--tsv" ]; then
    tsv=1
    shift
fi
if [ $# -ne 1 ] || [ ! -f "$1" ] || [ ! -r "$1" ]; then
    echo "sdd-brief: 用法: sdd-brief [--tsv] <计划文档.md>（不可读: ${1:-<未给参数>}）" >&2
    exit 1
fi

if [ "$tsv" -eq 1 ]; then
    exec "$HERE/extract.sh" "$1"
fi
"$HERE/extract.sh" "$1" | "$HERE/render.sh"
