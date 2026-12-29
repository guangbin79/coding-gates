# Worktree 线性历史铁律（worktree）

> 2026-12-29 自 ~/.dotfiles/docs/agents/knowledge/modules/ 迁入（组件规则随组件，真源本仓；文内指 dotfiles 的链接为历史引用）
> Last updated: 2026-09-29

## Overview
- 通用 Worktree 纪律，机器级规范；内容源为 HXProjectTemplate AGENTS.md「Git Worktree 线性历史铁律与原子命名规范」节全文上提
- Key files: `~/.config/opencode/AGENTS.md`（清单层「Git Worktree 铁律」节）
- Dependencies: `superpowers/using-git-worktrees`、`superpowers/finishing-a-development-branch` skill
- See also: [[principles]]

## 铁律

### 零容忍 (2026-09-23)
- **Chosen:** 除真正的 Trivial 变更（≤1 文件且 ≤20 行）外，所有修改必须在独立 Worktree 中进行
- **Reason:** 主工作区（含一切未提交改动）结构性不可触碰；同一仓库的并行任务互不纠缠
- **Source:** 2026-12-23 事故——3 文件改动主仓直改且主会话误判「无此规则」：12-16 清单收敛把本条挤出常驻注入面（AGENTS.md 清单仅余命名落位），叠加热层错误事实放大误判；零容忍行已回归 AGENTS.md 清单节。agora 并行开发下主仓裸奔＝N 个 worker 互踩，影响按并行度放大

### 物理拓扑对齐 (2026-09-23)
- **Chosen:** 所有 Worktree 直接签出在当前 Repo 的同级父目录下（Workspace 根目录）
- **Reason:** 保证所有 `../<兄弟目录>` 相对路径物理拓扑 100% 等价，相对路径引用在任何 worktree 内行为一致

### 防冲突命名公式 (2026-09-23)
- **Chosen:** `../${CURRENT_REPO_NAME}__wt-${TASK_TYPE}-${BRIEF_NAME}__${MMDDHHMM}`
- **约束:** Worktree 目录名严禁使用斜杠 `/`
- **示例:** `../hx-project__wt-feat-poi_fts5__06081530`

### 多 Agent 并发修正 (2026-09-23)
- **Chosen:** 编排器（主控会话）发起并发任务或重试时，必须在时间戳后追加 4 位随机 Hash，如 `__06081530-a1b2`（连字符形态；git-guard WT_NAME_RE 正则 `-[A-Za-z0-9]{4}` 为准——2026-12-23 会话按旧示例下划线形态两连拒后修正）
- **Reason:** 防同分钟并发/重试撞名；同名孤儿分支残留时先 `git branch -D` 清理再重试
- **Amended:** 2026-12-24 示例分隔符笔误修正（连字符，对齐 git-guard WT_NAME_RE；下划线形态全链路不被认领）

### 线性历史 (2026-09-23)
- **Chosen:** 严格采用 Rebase 与 `--ff-only` 合并，禁止产生 Merge Commit
- **Amended:** 2026-12-09 跨分支整合改以 squash 为准（见下条），真合并仍禁

### Squash 整合放行 (2026-12-09)
- **Chosen:** 多 agent 并行的跨分支整合以 squash 为准——`git merge --squash` 放行（不产生 Merge Commit），真合并（无旗标）仍禁；rebase 退出跨分支整合，仅留本地整理用途
- **Reason:** squash 保持线性历史且保留分支边界；并行开发下跨分支 rebase 会改写他人可见历史
- **Source:** 用户 2026-12-09 裁定；git-guard 已同步放行 --squash

### Worktree janitor 代管清理 (2026-12-09)
- **Chosen:** worktree 用毕清理由 git-guard janitor 代管——execute.before 观测本会话 add（合规命名才入册，await 进钩子内），空闲巡检：树净（.review-loop/.agent-experiences 自噪声除外）∧ 分支树与主干 HEAD 树一致（diff --quiet，对 squash 鲁棒）→ 自动 `remove --force` + `branch -D`；否则 nudge 催办（30min 冷却）
- **Reason:** 机械可判定部分（树一致性）自动化，时序判断（审查绿）保留给 nudge；主干前进（如日报 cron 提交）致树不一致时正确转 nudge 不误删——2026-12-09 实弹：注册/巡检/树差异门/催办全链路验证
- **Source:** 用户裁定 janitor 进 git-guard；根因链（execute.after 不覆盖 bash＋钩子内悬空 promise 被丢弃）见经验 20261209-150019-1607

### 原生工具面守卫＋规则源收敛 (2026-12-16)
- **Chosen:** ①opencode 内置 worktree_create 工具禁用（落位 ~/.local/share/opencode/worktree/＝非主仓同级）——git-guard v2.5 对 Code Mode execute 工具代码文本启发式拦截＋教学走 shell；②全局 AGENTS.md「Git Worktree 铁律」节收敛为纯纪律（命名落位＋线性历史），GIT_GUARD_OFF 豁免与 janitor 代管等 OpenCode 实现细节自 AGENTS.md 撤至本页
- **Reason:** AGENTS.md 是跨工具契约，不为单一 coding agent 的机制背书实现细节（用户裁定 2026-12-16）；守卫规则源收敛到 git-guard.ts 自身（代码即规则，防 AGENTS.md↔插件双源漂移）
- **Source:** 2026-12-16 漏拦事故——worktree_create 经 Code Mode execute 内联调用绕过命令面守卫，worktree 错位返工迁移；fail-open 残余缺口（变量间接绕过不设防）记录于 git-guard.ts 头注，升级条件：实际二次事故

### worktree_create 工具落位修复 (2026-12-24)
- **Chosen:** 全局 opencode 配置 worktree.directory=".."（相对 canonical checkout 解析＝主仓同级父目录），内置 worktree_create 落位合规化；git-guard 对应拦截腿语义翻转为 name 公式校验（coding-gates 同日单）
- **Reason:** 修落位优于禁用——工具变合规接口免 shell 手敲；12-16 条的 fail-open 残余缺口（变量间接绕过）随校验语义收敛为 fail-close
- **Source:** 用户 2026-12-24 裁定路线 A；config 能力实证（opencode v2.6.7 schema worktree 键＋官方 docs Worktrees 节「appends the requested or generated worktree name」）
- **Supersedes（部分）:** 「原生工具面守卫＋规则源收敛 (2026-12-16)」①——落位前提失效，拦截翻转为校验；启发式本体与兜底闸保留

### worktree strategy 插件落地 (2026-12-24)
- **Chosen:** coding-gates 家规插件注册 worktree strategy（{type,brief} 编码入、公式名＋连字符随机后缀结构性保证、同级父目录落位、jsonl 入册喂 janitor）；T1 校验腿 accept 集扩展编码形态；wt-new（shell 面）与 strategy（工具面）两铸名共享 wt-name-cases.tsv 夹具防漂移
- **Reason:** 生成与校验分工——strategy 结构性杜绝「拼错名/丢随机数」，校验腿降级为保险；反射弧四层全闭环（常驻面→路由腿→兜底腿→生成器）
- **Source:** 用户 2026-12-24 裁定 T3「验证实施」；coding-gates 三单链 5fa9392/2eb2b75/4f704c8＋预审 6+8 条裁决

### 级联清理 (2026-09-23)
- **Chosen:** 任务完成后必须 `git worktree remove --force` 彻底清理物理目录，并自动执行 `git branch -d`
- **Reason:** 残留构建产物致 remove 失败时可 --force（工作树本即一次性）；分支保留待合并，合并由用户或主会话执行

### 审查推迟清理 (2026-09-29)
- **Chosen:** 凡 review-loop 覆盖的 worktree（含主会话自用），清理推迟到审查绿后，由主父会话执行级联清理；任务内仅提交与回并，不 remove
- **Reason:** review-loop 以 worktree 根为评审范围（equiv roots），任务内 remove 会使自动评审失去目标；审查绿后级联清理兜底

## Practices

### 创建流程
- 调用 `superpowers/using-git-worktrees` skill，等待创建完成后再开发
- 开发全程在 worktree 内进行，禁止直接在主工作区修改文件

### 完成流程
- 确保测试通过后再进入完成流程
- 调用 `superpowers/finishing-a-development-branch` skill，在合并/PR/清理中选择

## Supersedes
- **Superseded:** 各项目仓 `docs/agents/core/worktree.md` 的 feature/fix/refactor/docs 分支命名表（`feature/<功能名>` 等）与 `__wt-` 命名公式矛盾，自 2026-09-23 起废弃，分支命名一律以本文「防冲突命名公式」为准
