# coding-gates

[![made for opencode v2](https://img.shields.io/badge/made%20for-opencode%20v2-6e7bff.svg)](https://opencode.ai)

[English](README.md) | [简体中文](README.zh-CN.md)

Three development quality gates for [opencode](https://opencode.ai) v2 as a standalone product repo — **req-gate** (the entry gate), **goal-gate** (the goal qualification gate) and **review-loop** (the exit loop) — plus two post-write gates, **recall-check** (code-recall self-check) and **syntax-check** (post-write syntax adjudication), and an on-demand formal verification entry, **formal-verify** (C/C++ → ESBMC, Python → ESBMC Python frontend + CrossHair dual-arm, bash/TS explicitly SKIPped). Extracted from [guangbin79/dotfiles](https://github.com/guangbin79/dotfiles) as symlink-deployed plugins with builtin-only imports (`node:*` only), shipped with companion commands, hooks, CLI and tests.

> **Super Agent pillars**: this repo is the **discipline** pillar (req-gate entry gate + goal-gate goal qualification + review-loop exit loop + recall-check/syntax-check post-write gates). The other two: [agents-agora](https://github.com/guangbin79/agents-agora) (**orchestration**, the dispatch Router) · [silicon-memory](https://github.com/guangbin79/silicon-memory) (**memory**, memory/state separation). Memory feeds decisions, discipline produces acceptance, orchestration strings the loop — together they form the super agent implementation.

![Super Agent pillars architecture](docs/img/super-agent-pillars.png)

## Quick Start

Prerequisites: [opencode](https://opencode.ai) v2, `bash`, `git`. review-loop optionally pairs with [OpenCodeReview](https://github.com/alibaba/open-code-review/blob/main/plugins/open-code-review/opencode/README.md): without it the final gate still runs its zero-shared review as usual, but the ocr quick screen and the "ocr clean" exemption are unavailable — the installer prints an install hint to stderr, never blocks. syntax-check probes `python3` and `bun` (optional): missing ones print a one-line stderr hint and their layers are silently skipped — nothing is auto-installed.

```bash
git clone https://github.com/guangbin79/coding-gates.git
cd coding-gates
./install.sh req-gate      # deploys 3 symlinks
./install.sh review-loop   # deploys 2 symlinks
./install.sh goal-gate     # deploys 1 symlink
./install.sh recall-check  # deploys 1 symlink
./install.sh syntax-check  # deploys 1 symlink
./install.sh ocr-lint-rules  # deploys 1 symlink (global ocr review rules)
./install.sh formal-verify  # deploys 2 symlinks (skill + formal-verify CLI)
./install.sh ts-guard       # deploys a pre-commit hook into this repo (bun run check gate)
./install.sh policy-inject  # deploys 2 symlinks (session-start policy plugin + policy text)
```

No args or a bad arg prints usage and exits non-zero. A target that already exists and does **not** resolve (via `readlink -f`) into this repo is refused with 「拒绝覆盖：<目标>（指向 <现状>）。接管请确认后手工处理或删除后重跑」 and exit 1 — your existing tooling is never clobbered; in-repo or missing targets are (re-)linked idempotently; restart opencode (or reload plugins) after installing.

## Components

**req-gate — the entry gate.** An `execute.before` plugin: the session's first product edit/write is blocked until a requirement-gate record exists at `<TMPDIR||/tmp>/opencode/req-gate/<sessionID>.md` — acceptance criteria written before code: `PASS(trivial)` (≤1 file, ≤20 lines), `PASS` (executable acceptance list) or `ESCALATE`. Before a full `PASS` lands, a zero-shared critique step challenges the list and the approach (one round; critical findings must be fixed). Companions: the `req-check` CLI and the `/req-gate` command.

**review-loop — the exit loop.** A completion plugin: when the session made product edits after its last review, the next idle nudges it to run `/review-loop` — judge → review → fix → green gate → re-review → report. On startup it self-configures `core.hooksPath` (only when unset), so post-commit stamping works without deploying hooks. Companions: post-commit/post-checkout/pre-push hooks, the `/review-loop` command, the knowledge module and the e2e suite.

**goal-gate — the goal qualification gate.** Runs before the dispatch chain: a dispatching session, or one receiving an issue-style external goal, passes three checks — achievable (survey the live environment, never judge from memory), verifiable (mechanically decidable acceptance) and two-level closure (goal → sub-goal → leaf task in a three-layer tree). Criteria live in `goal-gate/module/goal-gate.md` as the harness-agnostic truth source; `goal-gate/opencode/SKILL.md` binds this environment. Over-limit complexity goes back to the goal source — never force-split deeper.

**recall-check — post-write code-recall self-check.** One component, two sides: experience captures carry a code fingerprint (write), and after each logical unit the agent queries semantic memory by summary + identifiers to avoid re-stepping known pits (check). Criteria source in `recall-check/module`, the opencode binding deploys via install.sh.

**syntax-check — post-write syntax gate.** An `execute.after` plugin: after a checked file is written or edited it runs that layer's syntax adjudicator (10 s timeout) and appends a failure summary to the tool output so the model fixes it in place; passes stay silent. A missing adjudicator silently skips its layer — the installer prints a hint but never installs.

| Layer | Extensions | Adjudicator | Missing tool |
|---|---|---|---|
| shell | `.sh` | `bash -n` + `shellcheck -x -S warning` + `shfmt -d -i 4` (format) | layer silently skipped |
| python | `.py` | `python3` `ast.parse` (utf-8-sig) + `ruff` | layer silently skipped |
| JS (ESM/CJS) | `.mjs`/`.cjs` | `node --check` | layer silently skipped |
| TypeScript | `.ts`/`.mts`/`.cts` | `bun build --no-bundle` (syntax layer) + engineering conditional arms: `tsc --noEmit -p` / `biome check` fire only when the edited file's realpath finds a nearest `tsconfig.json`/`biome.json` upward **and** the binary is on `PATH` — either missing silently skips | layer silently skipped |

Engineering gate for the repo itself: `bun install && bun run check` (`tsc --noEmit` + `biome check .`).
| C | `.c` | `cc`→`gcc`→`clang` with `-fsyntax-only` | layer silently skipped |
| C++ | `.cpp`/`.cc`/`.cxx` | `c++`→`g++`→`clang++` with `-fsyntax-only` | layer silently skipped |

**formal-verify — on-demand formal verification.** A CLI (and skill) routing by extension: `.c`/`.cpp`/`.cc`/`.cxx` run ESBMC, `.py` runs ESBMC's Python frontend (assert-driven, contract-free) plus CrossHair contract checking — either arm's true counterexample FAILs, .py-arm timeouts/unwinding violations report as incomplete (non-blocking SKIP), frontend conversion failures SKIP as a tool-domain gap; bash/TS and other extensions are explicitly SKIPped (no production-grade formal tools). A missing tool is fail-open — the arm SKIPs with a one-line install hint, nothing is auto-installed. C entry semantics: calling `main` with concrete arguments verifies only that concrete path — pass the function's parameters in as uninitialized locals to verify all inputs; Python functions need `pre:`/`post:` contract docstrings or they are not checkable.

**ocr-lint-rules — global ocr review rules.** Deploys `ocr-lint-rules/rule.json` as a symlink to `~/.opencodereview/rule.json` — the global review-rules layer of the [OpenCodeReview](https://github.com/alibaba/open-code-review/blob/main/plugins/open-code-review/opencode/README.md) `ocr` CLI — so editing the repo file takes effect immediately, no reinstall.

**ocr-queue-gate — OCR serial queue.** Wraps the upstream `ocr_review` tool (`./install.sh ocr-queue-gate`) so concurrent reviews queue serially instead of racing the shared local endpoint, with a heartbeat marker so a long queue wait doesn't look like a hung session.

Internal mechanics of every component — critic protocol, review-loop anchor contract, goal-gate tree, C/C++ noise gate, ocr rule precedence, queue locking: [docs/components.md](docs/components.md).

## Deployment Targets

| Gate | Symlink | Repo source |
|---|---|---|
| req-gate | `~/.config/opencode/plugins/req-gate-enforcer.ts` | `req-gate/req-gate-enforcer.ts` |
| req-gate | `~/.config/opencode/commands/req-gate.md` | `req-gate/command.md` |
| req-gate | `~/.local/bin/req-check` | `req-gate/req-check` |
| review-loop | `~/.config/opencode/plugins/review-loop-trigger.ts` | `review-loop/review-loop-trigger.ts` |
| review-loop | `~/.config/opencode/commands/review-loop.md` | `review-loop/command/review-loop.md` |
| goal-gate | `~/.config/opencode/skills/goal-gate` | `goal-gate/opencode` |
| recall-check | `~/.config/opencode/skills/recall-check` | `recall-check/opencode` |
| syntax-check | `~/.config/opencode/plugins/syntax-check.ts` | `syntax-check/syntax-check.ts` |
| ocr-queue-gate | `~/.config/opencode/plugins/zz-ocr-queue-gate.ts` | `ocr-queue-gate/ocr-queue-gate.ts` |
| ocr-lint-rules | `~/.opencodereview/rule.json` | `ocr-lint-rules/rule.json` |
| batch-edit | `~/.config/opencode/plugins/batch-edit.ts` | `batch-edit/batch-edit.ts` |
| config-restart-nudge | `~/.config/opencode/plugins/config-restart-nudge.ts` | `config-restart-nudge/config-restart-nudge.ts` |
| policy-inject | `~/.config/opencode/plugins/policy-inject.ts` | `policy-inject/policy-inject.ts` |
| policy-inject | `~/.config/opencode/plugins/policy-inject/policy.md` | `policy-inject/policy.md` |

## Verification

```bash
bash -n install.sh && bash tests/install_sandbox.sh
```

The sandbox test runs the installer under a throwaway `HOME` (mktemp) and asserts 36 checks: all targets deploy with symlinks resolving into the repo, re-runs are idempotent, pre-set foreign targets are refused with exit 1, the python3/bun dependency probes print hints only when missing, and the deployed ocr review rules resolve in a sandboxed `HOME` (four checks conditionally skip when `python3`/`bun`/`ocr` themselves are absent). Live e2e is the operator's step: after deploying and restarting the opencode service, run `review-loop/e2e/review-loop-e2e.sh` (needs tmux + a live opencode serve).

## Configuration

| Env | Default | Description |
|-----|---------|-------------|
| `REQ_GATE_OFF` | off | `=1` makes req-gate inert (uninstall = delete the symlink) |
| `REQ_GATE_DEBUG` | off | `=1` appends gate decisions to the req-gate debug log |
| `REVIEW_LOOP_OFF` | off | `=1` makes review-loop inert |
| `REVIEW_LOOP_DEBUG` | off | `=1` logs every gate evaluation under `.review-loop/` |
| `REVIEW_LOOP_IDLE_MIN_S` | `10` | Idle seconds before completion gates run (e2e/dry-run knob) |
| `REVIEW_LOOP_COOLDOWN_S` | `600` | Marker cooldown window between injections (e2e/dry-run knob) |
| `OCR_QUEUE_HEARTBEAT_MS` | `30000` | Heartbeat touch interval of the ocr queue gate (e2e/dry-run knob) |
| `OCR_QUEUE_DEBUG` | off | `=1` appends queue-gate decisions to `<cwd>/.review-loop/.ocr-queue-gate.log` |

## Safety Model

- **Symlink-only deployment** — the plugins keep builtin-only imports (`node:*` resolves through the runtime); copying them next to a plugin loader with bare imports hangs silently. Never convert the symlinks to copies.
- **Refuse-overwrite guard** — foreign files at deployment targets are never replaced; takeover is a manual, confirmed step.
- **Kill switches** — `REQ_GATE_OFF=1` / `REVIEW_LOOP_OFF=1` make each plugin inert without touching files.
- **State stays out of the repo** — req-gate records live under `TMPDIR`; `.review-loop/` is machine-local and gitignored.

## FAQ

**How do I update?**

```bash
git pull --ff-only
./install.sh <target>
```

Deployment is by symlink to this repo, so a pull is enough; the installer just refreshes links (idempotent).

**How do I uninstall?** Delete the symlinks from the table above (and optionally `git config --unset core.hooksPath` in repos where it points into this checkout, plus the `.review-loop/` marker). Or set the two `*_OFF` switches for a soft disable.

**Does it still need dotfiles?** No. The 2026-11-08 extraction made the artifact root self-locating inside this repo; the `~/.dotfiles` fallback only remains for legacy dotfiles-era layouts.

**Platforms?** Linux (verified, the development environment). macOS should work (bash + coreutils + node only) but is not verified.

## Documentation

- [docs/components.md](docs/components.md) — per-component internal mechanics (critic protocol, review-loop anchor contract, goal-gate tree, syntax-check noise gate, ocr rule precedence, queue locking)
- [review-loop/module/review-loop.md](review-loop/module/review-loop.md) — review-loop criteria source (zh)
- [goal-gate/module/goal-gate.md](goal-gate/module/goal-gate.md) — goal-gate criteria source (zh)
- [recall-check/module/recall-check.md](recall-check/module/recall-check.md) — recall-check criteria source (zh)

## License

This repository is an extraction from [guangbin79/dotfiles](https://github.com/guangbin79/dotfiles); no separate license file is shipped yet.
