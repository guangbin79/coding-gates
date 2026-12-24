#!/usr/bin/env bash
# tests/manifest-selftest.sh — deploy/manifest.json 双向校验（A1-A4）：
# A1 manifest 声明的每个 symlink 挂载真实存在且 realpath==声明源
# A2 运行面每条目被 mounts 覆盖或列 unmanaged 例外表（防漏盘）；磁盘非链接条目必须标 mode=copy
# A3 manifest copy 件磁盘在位且未变 symlink（零部署形态变更哨）
# A4 JSON 可解析＋结构字段齐（mounts 五字段/mode 枚举/harness_scope；repo_components status 枚举；unmanaged 串数组）
set -u
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
M="$REPO/deploy/manifest.json"
fail=0
chk() { if [ "$2" -eq 0 ]; then echo "PASS $1"; else fail=$((fail+1)); echo "FAIL $1"; fi; }

FACE="$(jq -r '.plugins_face' "$M" 2>/dev/null)"; FACE="${FACE/#\~/$HOME}" # 挂载面单一真源取自 manifest（~ 展开）

# A4 结构
bad4="$(jq -r '.mounts[]|select([("component","mount","mode","source","harness_scope")[]|has(.)]|all|not)|.mount' "$M" 2>/dev/null)"
bad4+="$(jq -r '.mounts[]|select(((.mode=="symlink" or .mode=="copy") and .harness_scope=="opencode")|not)|.mount' "$M" 2>/dev/null)"
bad4+="$(jq -r '.repo_components[]|select(([("component","path","status")[]|has(.)] and (.status=="deployed" or .status=="pending"))|not)|.component' "$M" 2>/dev/null)"
bad4+="$(jq -r '.unmanaged[]|select(type!="string")' "$M" 2>/dev/null)"
jq -e '.version and .plugins_face and (.mounts|type=="array") and (.repo_components|type=="array") and (.unmanaged|type=="array")' "$M" >/dev/null 2>&1 || bad4+="顶层键缺失/JSON 不可解析"
a4rc=0; [ -z "$bad4" ] || { a4rc=1; echo "A4 详情: $bad4"; }
chk "A4 JSON 可解析＋结构字段齐" $a4rc

# A1 symlink 挂载在位且指向声明源
a1rc=0
while IFS=$'\t' read -r mnt src; do
  real="$(readlink -f "$FACE/$mnt" 2>/dev/null || true)"
  if [ ! -L "$FACE/$mnt" ]; then echo "A1 详情: $mnt 不在位/非链接"; a1rc=1
  elif [ "$real" != "$src" ]; then echo "A1 详情: $mnt realpath=$real ≠ 声明 $src"; a1rc=1; fi
done < <(jq -r '.mounts[]|select(.mode=="symlink")|[.mount,.source]|@tsv' "$M" 2>/dev/null)
chk "A1 symlink 挂载在位且指向声明源" $a1rc

# A3 copy 件磁盘在位且未变 symlink
a3rc=0
while IFS= read -r mnt; do
  if [ -L "$FACE/$mnt" ] || [ ! -e "$FACE/$mnt" ]; then echo "A3 详情: $mnt 磁盘缺失或为 symlink 而 manifest 标 copy"; a3rc=1; fi
done < <(jq -r '.mounts[]|select(.mode=="copy")|.mount' "$M" 2>/dev/null)
chk "A3 copy 件磁盘在位且未变 symlink" $a3rc

# A2 运行面全条目覆盖（manifest∪unmanaged 双向：未盘新条目即红，防漏盘）
a2rc=0
while IFS= read -r name; do
  declared="$(jq -r --arg n "$name" '.mounts[]|select(.mount==$n)|.mode' "$M" 2>/dev/null)"
  inun="$(jq -r --arg n "$name" '.unmanaged|index($n)|length' "$M" 2>/dev/null)"
  if [ -z "$declared" ] && [ "$inun" = "0" ]; then echo "A2 详情: $name 未被 manifest 覆盖且不在 unmanaged"; a2rc=1 # select 无命中 jq 输出空串（非 null）
  elif [ -n "$declared" ] && [ ! -L "$FACE/$name" ] && [ "$declared" != "copy" ]; then echo "A2 详情: $name 磁盘非链接而 manifest mode=$declared"; a2rc=1; fi
done < <(find "$FACE" -mindepth 1 -maxdepth 1 -printf '%f\n' 2>/dev/null | sort)
chk "A2 运行面全条目被覆盖（manifest∪unmanaged）" $a2rc

if [ $fail -eq 0 ]; then echo "manifest-selftest: 全绿"; else echo "manifest-selftest: $fail 项失败"; fi
exit $fail
