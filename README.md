# coding-gates

[![made for opencode v2](https://img.shields.io/badge/made%20for-opencode%20v2-6e7bff.svg)](https://opencode.ai)

[English](README.md) | [简体中文](README.zh-CN.md)

> TL;DR: A machine-discipline gate suite for [opencode](https://opencode.ai) v2 — write acceptance criteria before code (req-gate), qualify goals before dispatch (goal-gate), run the review loop before exit (review-loop), self-check code recall and syntax post-write, plus on-demand formal verification.

## Quick Start

Prerequisites: [opencode](https://opencode.ai) v2, `bash`, `git`. Optional dependencies are auto-installed per mapping then re-checked (apt/pip3/npm/pipx/curl; bun via its official installer, which appends PATH to your shell rc; `GATES_AUTO_INSTALL=0` opts out to hint-only); anything still missing after re-check is only hinted on stderr, never blocking: without [OpenCodeReview](https://github.com/alibaba/open-code-review/blob/main/plugins/open-code-review/opencode/README.md) review-loop's final gate still runs — only the ocr quick screen and "ocr clean" exemption are unavailable; without `python3`/`bun` syntax-check silently skips those layers.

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

`./install.sh` with no or a bad arg prints the full 20-target usage and exits non-zero — the list above shows the headline gates only. Deployment is symlink-only and idempotent; a foreign file already at a target is never overwritten (refused with exit 1; takeover is a manual, confirmed step). Restart opencode (or reload plugins) after installing.

> **Super Agent pillars**: this repo is the **discipline** pillar. The other two: [agents-agora](https://github.com/guangbin79/agents-agora) (**orchestration**) · [silicon-memory](https://github.com/guangbin79/silicon-memory) (**memory**) — memory feeds decisions, discipline produces acceptance, orchestration strings the loop.

![Super Agent pillars architecture](docs/img/super-agent-pillars.png)

## Components

**req-gate — the entry gate.** An `execute.before` plugin: the session's first product edit/write is blocked until a requirement-gate record lands — acceptance criteria written before code, one of `PASS(trivial)` (≤1 file, ≤20 lines), `PASS` (executable acceptance list) or `ESCALATE`; before a full `PASS` lands, a one-round zero-shared critique step challenges the list and the approach (critical findings must be fixed). Companions: the `req-check` CLI and the `/req-gate` command.

**review-loop — the exit loop.** A completion plugin: when the session made product edits after its last review, the next idle nudges it to run `/review-loop` (judge → review → fix → green gate → re-review → report); on startup it self-configures `core.hooksPath` only when unset. Anchor contract: [docs/components.md](docs/components.md).

**goal-gate — the goal qualification gate.** Runs before the dispatch chain: three checks — achievable (survey the live environment, never judge from memory), verifiable (mechanically decidable acceptance) and two-level closure (goal → sub-goal → leaf in a three-layer tree); over-limit complexity goes back to the goal source, never force-split deeper. Criteria truth source: `goal-gate/module/goal-gate.md`.

**recall-check — post-write code-recall self-check.** One component, two sides: experience captures carry a code fingerprint (write), and after each logical unit the agent queries semantic memory by summary + identifiers to avoid re-stepping known pits (check).

**syntax-check — post-write syntax gate.** An `execute.after` plugin: after a checked file is written or edited it runs that layer's syntax adjudicator (10 s timeout) and appends a failure summary to the tool output so the model fixes it in place; passes stay silent. A missing adjudicator silently skips its layer — mapped tools are auto-installed first (`GATES_AUTO_INSTALL=0` opts out), and anything still missing is only hinted on stderr, never blocking.

| Layer | Extensions | Adjudicator | Missing tool |
|---|---|---|---|
| shell | `.sh` | `bash -n` + `shellcheck -x -S warning` + `shfmt -d -i 4` (format) | layer silently skipped |
| python | `.py` | `python3` `ast.parse` (utf-8-sig) + `ruff` | layer silently skipped |
| JS (ESM/CJS) | `.mjs`/`.cjs` | `node --check` | layer silently skipped |
| TypeScript | `.ts`/`.mts`/`.cts` | `bun build --no-bundle` (syntax layer) + engineering conditional arms: `tsc --noEmit -p` / `biome check` fire only when the edited file's realpath finds a nearest `tsconfig.json`/`biome.json` upward **and** the binary is on `PATH` — either missing silently skips | layer silently skipped |
| C | `.c` | `cc`→`gcc`→`clang` with `-fsyntax-only` | layer silently skipped |
| C++ | `.cpp`/`.cc`/`.cxx` | `c++`→`g++`→`clang++` with `-fsyntax-only` | layer silently skipped |

**formal-verify — on-demand formal verification.** Routes by extension: `.c`/`.cpp`/`.cc`/`.cxx` run ESBMC, `.py` runs ESBMC's Python frontend plus CrossHair contract checking (either arm's true counterexample FAILs), bash/TS explicitly SKIPped; a missing tool fail-open SKIPs its arm with an install hint. C entry semantics: calling `main` with concrete arguments verifies only that concrete path — pass the parameters in as uninitialized locals to verify all inputs. Judgment order, SKIP taxonomy and contracts: [docs/components.md](docs/components.md).

**ocr-lint-rules — global ocr review rules.** Deploys `ocr-lint-rules/rule.json` as a symlink to `~/.opencodereview/rule.json` — the [OpenCodeReview](https://github.com/alibaba/open-code-review/blob/main/plugins/open-code-review/opencode/README.md) `ocr` CLI's global review-rules layer — so editing the repo file takes effect immediately, no reinstall; **ocr-queue-gate — OCR serial queue.** Wraps the upstream `ocr_review` tool so concurrent reviews queue serially instead of racing the shared local endpoint, with a heartbeat marker so a long queue wait doesn't look like a hung session. **sdd-plan-gate — plan-document write gate.** An `execute.before` plugin: an edit/write/batch_edit landing in `docs/superpowers/plans/*.md` materializes the post-write final content to a temp file, runs `sdd-lint` on it, and blocks the write with the findings verbatim on violations (`SDD_PLAN_GATE_OFF=1` opts out); the `/sdd-lint` command is the on-demand entry to the same linter.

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
| dispatch-gate | `~/.config/opencode/plugins/dispatch-gate-enforcer.ts` | `dispatch-gate/dispatch-gate-enforcer.ts` |
| syntax-check | `~/.config/opencode/plugins/syntax-check.ts` | `syntax-check/syntax-check.ts` |
| ocr-queue-gate | `~/.config/opencode/plugins/zz-ocr-queue-gate.ts` | `ocr-queue-gate/ocr-queue-gate.ts` |
| ocr-lint-rules | `~/.opencodereview/rule.json` | `ocr-lint-rules/rule.json` |
| batch-edit | `~/.config/opencode/plugins/batch-edit.ts` | `batch-edit/batch-edit.ts` |
| config-restart-nudge | `~/.config/opencode/plugins/config-restart-nudge.ts` | `config-restart-nudge/config-restart-nudge.ts` |
| policy-inject | `~/.config/opencode/plugins/policy-inject.ts` | `policy-inject/policy-inject.ts` |
| policy-inject | `~/.config/opencode/plugins/policy-inject/policy.md` | `policy-inject/policy.md` |
| sdd-plan-gate | `~/.config/opencode/plugins/sdd-plan-gate.ts` | `sdd-plan-gate/sdd-plan-gate.ts` |
| sdd-plan-gate | `~/.config/opencode/commands/sdd-lint.md` | `sdd-lint/command.md` |

## Verification

```bash
bash -n install.sh && bash tests/install_sandbox.sh   # sandbox: 39 assertions under a throwaway HOME (symlinks land in-repo / idempotent re-runs / foreign targets refused / probes hint only; some checks conditionally skip without python3/bun/ocr)
bun install && bun run check                          # engineering gate for the repo itself: tsc --noEmit + biome check .
```

Live e2e is the operator's step: after deploying and restarting opencode, run `review-loop/e2e/review-loop-e2e.sh` (needs tmux + a live opencode serve).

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

Gate mechanics behind these behaviors: [docs/components.md](docs/components.md).

## FAQ

**How do I update?**

```bash
git pull --ff-only       # deployment is symlinks into this repo — a pull takes effect immediately
./install.sh <target>    # the installer just refreshes links (idempotent)
```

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
