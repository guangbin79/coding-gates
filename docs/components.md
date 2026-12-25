# Components — Internal Mechanics

> Details moved out of the README: each component's internal protocol, boundaries and deployment notes. The syntax-check layer/adjudicator table lives in the README.

## req-gate

- **Record**: `<TMPDIR||/tmp>/opencode/req-gate/<sessionID>.md` — out-of-repo so worktrees stay clean. Verdicts: `PASS(trivial)` (≤1 file, ≤20 lines), `PASS` (executable acceptance list), `ESCALATE`.
- **Critic step** (since 2026-11-21): before a full `PASS` lands — draft a 2-3 line approach, recall similar incident memories as hints, then a critic subagent challenges the list and the approach (exactly one round; critical findings must be fixed). The conclusion is recorded as a `CRITIC: PASS/REVISED/SKIPPED` line.
- **req-check CLI** (`~/.local/bin/req-check`): cross-checks `docs/reqs/scratch.md` entries against `Req:` tags in code.
- **`/req-gate` command**: the in-editor way to draft the record.

## review-loop

- **Idle trigger**: completion plugin — when the session just made product edits after its last review, the next idle injects the `/review-loop` nudge (judge → review → fix → green gate → re-review → report).
- **ensureHooks / core.hooksPath**: on startup the plugin idempotently configures `core.hooksPath` (only when unset) so post-commit stamping works.
- **Anchor contract**: the `.review-loop/.last-reviewed` anchor and the `.review-base` review-chain root are maintained in the same round — the chain root proves coverage from the task's start over the full delivery. [agents-agora](https://github.com/guangbin79/agents-agora) checks these at `done` and re-checks before merge.
- **Hooks are not deployed**: the plugin self-configures `core.hooksPath` to its artifact root, which since the 2026-11-08 extraction resolves inside this repo (`review-loop/hooks`, beside the plugin). Legacy `review-loop/install.sh` (enroll/unenroll/audit helpers) now wires from this repo too.
- **Companions**: post-commit/post-checkout/pre-push hooks, the `/review-loop` command, the knowledge module ([review-loop/module/review-loop.md](../review-loop/module/review-loop.md)) and the e2e suite.

## goal-gate

- **Three checks**: achievable (survey the live environment envelope on the spot, never judge from memory) · verifiable (mechanically decidable acceptance) · two-level closure (goal → sub-goal → leaf task inside a three-layer tree; below layer 3 is the executor's space).
- **Structure = criteria truth source + thin binding**: `goal-gate/module/goal-gate.md` holds the harness-agnostic criteria (bindings reference it, never copy); `goal-gate/opencode/SKILL.md` binds the slots to this environment; the issue-agent references the criteria source via PROTOCOL.
- **Over-limit**: complexity beyond the gate goes back to the goal source (in-band question, or async drafted clarification/split) — never force-split deeper.

## recall-check

- **Write side**: experience captures carry a code fingerprint.
- **Check side**: after each logical unit the agent queries semantic memory by summary + identifiers to avoid re-stepping known pits.
- **Sources**: criteria truth in [recall-check/module/recall-check.md](../recall-check/module/recall-check.md); the opencode binding (`recall-check/opencode`) deploys via install.sh.

## syntax-check

The layer/adjudicator table lives in the README. This page records the C/C++ noise gate and its boundaries.

- **C/C++ noise gate**: only lines containing `error:` adjudicate; when every adjudicating line matches the missing-file fingerprints (`No such file or directory` / `file not found` / `no input files`) the file is silently skipped — a real syntax error still FAILs, and the loose fingerprints also swallow the write-then-delete race.
- **Boundary 1 — headers**: `.h`/`.hpp` are never adjudicated (headers have no independent compile context).
- **Boundary 2 — std ceiling**: the host compiler's default `-std` is the ceiling — C++17+ features can false-FAIL on an old g++; the gate deliberately pins no `-std`.
- **Boundary 3 — imports**: `bun build --no-bundle` does not resolve imports, so missing modules never false-FAIL. `node --check` is JS-only by design (it rejects valid TypeScript).

## ocr-lint-rules

- **Deployment**: `ocr-lint-rules/rule.json` is symlinked to `~/.opencodereview/rule.json`, the global review-rules layer of the [OpenCodeReview](https://github.com/alibaba/open-code-review/blob/main/plugins/open-code-review/opencode/README.md) `ocr` CLI — editing the repo file takes effect immediately, no reinstall (the continuous-supplement mechanism).
- **Rule discovery precedence**: custom `--rule` > project `.opencodereview/rule.json` > global `~/.opencodereview/rule.json` > system built-in. Each entry maps a doublestar glob (`**`, `{a,b}` braces) to a review guideline.
- **merge_system_rule**: `true` merges with the matched system rule instead of replacing it — all seed rules are `true`, keeping the system correctness/security/performance dimensions.
- **Seed coverage**: code paths only (`.sh`/`.bash`, `.py`, `.ts`/`.mts`/`.cts`) with machine-checkable lint discipline.
- **Verification**: `ocr rules check <file>`; selftest: `bash tests/ocr-lint-rules-selftest.sh`.

## ocr-queue-gate

- **Wrap point**: wraps the upstream `ocr_review` tool at the plugin layer; the official `open-code-review.ts` stays untouched.
- **flock**: before running the wrapped review it acquires a machine-level lock at `~/.opencodereview/review.lock` — a `flock` holder subprocess keeps the lock while stdin stays open, so it self-releases if the process dies. Concurrent reviews queue serially instead of racing the shared local GLM endpoint.
- **Heartbeat**: for the whole wait+run it touches `<session cwd>/.review-loop/.ocr-queue-wait` (default every 30 s) so a long queue wait doesn't look like a hung session to external watchers; the marker is removed on completion.
- **No-op condition**: if the `ocr_review` tool name disappears (ocr replaced by another reviewer), the transform misses and the gate is inert.
- **Bypass surface**: `ocr` CLI calls made directly in the shell don't go through the tool and don't queue.
- **Fail-open**: lock failure runs unserialized.
- **`zz-` prefix rationale**: opencode runs plugin `tool.transform` callbacks in filename order, replaying them on every registry rebuild (verified on 2.6.3); the wrapper must run after the upstream `open-code-review.ts` registers `ocr_review` — a bare `ocr-queue-gate.ts` sorts before it and would silently no-op.
- **Compat baseline**: `./install.sh ocr-queue-gate` records an install-time baseline under `~/.config/opencode/plugins/open-code-review/.compat` (ocr CLI / opencode / upstream plugin real path) and prints a non-blocking `ocr version` notice.
