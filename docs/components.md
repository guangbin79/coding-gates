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
- **Engineering TS arms**: beyond the syntax layer, `.ts`/`.mts`/`.cts` get two conditional arms. They fire only when the edited file's **realpath** (symlinks resolved back to the source repo) finds a nearest `tsconfig.json`/`biome.json` walking upward **and** the binary (`tsc`/`biome`) is on `PATH`; either missing silently skips the arm (same semantics as a missing adjudicator). `tsc` runs `--noEmit -p <tsconfig dir>` (cwd = that dir, 30 s budget) over the whole project but adjudicates only error lines whose leading path token resolves to the edited file — zero hits for the file (including rc≠0) resets dedup and stays silent, never dumping whole-project output. `biome check <file>` (cwd = the `biome.json` dir, 15 s budget) reports on rc≠0. Both reuse the reflective dedup (file+arm keys, fingerprint `/\S/`). **PATH-only trust ruling** (explicit extension of the R1-C1 finding): the binaries are resolved through `PATH` only — repo-local paths like `node_modules/.bin` are never executed, because repo content must not silently decide what the hook runs; the config files are read-only anchors for discovery and cwd, never an execution entry. This narrows (does not contradict) the 2026-12-15 "no tsc arm" falsification, which struck the *unconditional single-file syntax arm*.
- **shfmt format arm**: a third parallel `.sh` arm runs `shfmt -d -i 4` (4-space = the repo's dominant style). A diff-shaped report (lines starting with `+`/`-`) FAILs with a `shfmt -w -i 4 <file>` fix hint; a tool-error-shaped report (parse errors — no `+`/`-` lines; shfmt 3.15 exits rc=1 on those, so the shape, not the rc, decides) FAILs hint-less on the whole output (the 二钉 non-zero-reports rule). Fingerprint lines are the `+`/`-` ones; dedup as usual.

## formal-verify

`formal-verify/opencode/formal-verify.sh` routes by extension: `.c`/`.cpp`/`.cc`/`.cxx` → ESBMC (`timeout $FV_TIMEOUT esbmc <f> --timeout $FV_TIMEOUT`; unwinding assertions are generated by default — ESBMC has no `--unwinding-assertions` flag), `.py` → dual-arm: ESBMC Python frontend (same invocation shape as the C arm, no unwind cap) then CrossHair (`crosshair check`), `.sh`/`.ts`/`.mts`/`.cts` and every other extension → explicit SKIP (no production-grade formal tools for bash/TS; migrate safety-critical logic to Python/C).

- **Exit codes**: `0` = all PASS/SKIP, `1` = any FAIL, `64` = no arguments. `FV_TIMEOUT` (default 120) caps per-file seconds, passed both to coreutils `timeout` and the tool's own timeout.
- **Judgment order** (short-circuit): verdict lines first, anchored to a standalone `VERIFICATION …` line — esbmc echoes source-derived text inline (a hostile file can plant `VERIFICATION SUCCESSFUL` in a failing assertion's trace), so substring matching is spoofable; diagnostic echoes always carry a `file:line` prefix and never own the whole line. `VERIFICATION FAILED` is checked before `SUCCESSFUL` (fail-closed when both appear) — the line, not the rc, is the verdict (esbmc can exit 0/1 on FAILED); then FAIL-timeout for coreutils rc 124 or esbmc's internal `--timeout` expiry (`ERROR: Timed out` with no verdict, verified on 8.9.0) with a "timeout ≠ unsafe" note; then any other rc → FAIL as tool error (first 10 lines, never dressed up as a verification verdict).
- **Fail-open**: a missing tool SKIPs its arm with an install hint (ESBMC release zip `ln -sf` into `~/.local/bin`; `pipx install crosshair-tool`) — install.sh hints but never installs; a target file that vanished mid-run (write-then-delete race) SKIPs; a Python file whose functions carry no `pre:`/`post:` contract docstrings SKIPs (anti-false-PASS); a .py-arm timeout or unwinding-assertion violation SKIPs as incomplete (non-blocking, never reported as a counterexample); an ESBMC Python-frontend conversion failure (rc=4/6) SKIPs as a tool-domain gap.

## ocr-lint-rules

- **Deployment**: `ocr-lint-rules/rule.json` is symlinked to `~/.opencodereview/rule.json`, the global review-rules layer of the [OpenCodeReview](https://github.com/alibaba/open-code-review/blob/main/plugins/open-code-review/opencode/README.md) `ocr` CLI — editing the repo file takes effect immediately, no reinstall (the continuous-supplement mechanism).
- **Rule discovery precedence**: custom `--rule` > project `.opencodereview/rule.json` > global `~/.opencodereview/rule.json` > system built-in. Each entry maps a doublestar glob (`**`, `{a,b}` braces) to a review guideline.
- **merge_system_rule**: `true` merges with the matched system rule instead of replacing it — all seed rules are `true`, keeping the system correctness/security/performance dimensions.
- **Seed coverage**: code paths only (`.sh`/`.bash`, `.py`, `.ts`/`.mts`/`.cts`) with machine-checkable lint discipline.
- **Verification**: `ocr rules check <file>`; selftest: `bash tests/ocr-lint-rules-selftest.sh`.

## ts-guard

`ts-guard/pre-commit` — a project-level check gate deployed as a git `pre-commit` hook into **coding-gates itself** (`./install.sh ts-guard`; `GATES_TS_GUARD_REPO` redirects to a sandbox repo for `tests/install_sandbox.sh`). It runs `bun run check` (tsc `--noEmit` + `biome check .`) before each commit and blocks on failure (tail of output to stderr). Missing pieces fail-open with one stderr line (exit 0): no `bun` on PATH, no `check` script in `package.json`, or `node_modules/.bin/tsc`/`biome` not regular files.

- **review-loop coexistence**: the hook deploys into the directory chain of `core.hooksPath` (resolved via `git rev-parse --git-path hooks`, relative output normalized against the repo top — same semantics as git's own relative hooksPath). When review-loop's `ensureHooks` has configured `core.hooksPath` (e.g. `review-loop/hooks`), the hook lands *in that directory* and coexists with post-commit stamping (different hook slots, never touched); when unset it lands in `.git/hooks` and tolerates being shadowed by a later hooksPath claim — rerun `./install.sh ts-guard` to re-chain. A foreign `pre-commit` is refused by the installer's `link()` guard (exit 1, never clobbered).
- **Trust model boundary** (explicit, complements the syntax-check PATH-only ruling — see [knowledge toolchain page](agents/knowledge/modules/toolchain.md)): PATH-only in the syntax-check engineering arms defends against *arbitrary user repo content being injected and executed via a global hook* (untrusted content surface). ts-guard's pre-commit runs `bun run check` from `package.json` scripts against the repo author's *own* `node_modules` behind an explicit commit action — a trusted, self-owned repo surface; its supply-chain responsibility lives in lockfile auditing, not this gate. Two different models; the PATH-only ruling stands.
- **Verification**: `bash tests/ts-guard-selftest.sh` (three assertions: clean check passes / dirty check blocks with visible tail output / missing pieces fail-open) plus `tests/install_sandbox.sh` §9 (deployment forms + foreign guard).

## ocr-queue-gate

- **Wrap point**: wraps the upstream `ocr_review` tool at the plugin layer; the official `open-code-review.ts` stays untouched.
- **flock**: before running the wrapped review it acquires a machine-level lock at `~/.opencodereview/review.lock` — a `flock` holder subprocess keeps the lock while stdin stays open, so it self-releases if the process dies. Concurrent reviews queue serially instead of racing the shared local GLM endpoint.
- **Heartbeat**: for the whole wait+run it touches `<session cwd>/.review-loop/.ocr-queue-wait` (default every 30 s) so a long queue wait doesn't look like a hung session to external watchers; the marker is removed on completion.
- **No-op condition**: if the `ocr_review` tool name disappears (ocr replaced by another reviewer), the transform misses and the gate is inert.
- **Bypass surface**: `ocr` CLI calls made directly in the shell don't go through the tool and don't queue.
- **Fail-open**: lock failure runs unserialized.
- **`zz-` prefix rationale**: opencode runs plugin `tool.transform` callbacks in filename order, replaying them on every registry rebuild (verified on 2.6.3); the wrapper must run after the upstream `open-code-review.ts` registers `ocr_review` — a bare `ocr-queue-gate.ts` sorts before it and would silently no-op.
- **Compat baseline**: `./install.sh ocr-queue-gate` records an install-time baseline under `~/.config/opencode/plugins/open-code-review/.compat` (ocr CLI / opencode / upstream plugin real path) and prints a non-blocking `ocr version` notice.

## policy-inject

`policy-inject/policy-inject.ts` — a session-start injection plugin (`./install.sh policy-inject`, target #20): on each session's context build it injects the global soft policy from `policy-inject/policy.md` into `event.system` once per session, prefixed `[policy] ` — carrying the AGENTS.md "retrieval strategy" sentence (structured/AST-first code search, run tests after rewrites, toolchain truth source in `docs/agents/knowledge/modules/toolchain.md`) as a repo-owned radiation surface. Follows the memory plugin's stable-line `session.hook("context")` precedent (minimal single-hook surface) and review-loop-trigger's artifact self-location (`realpathSync` of the plugin file — symlink deployment resolves into the repo, so the policy text always travels with the repo).

- **Read-at-inject**: `policy.md` is read on every injection, so editing the repo file takes effect immediately, no reinstall (ocr-lint-rules discipline); the installer additionally chains it to `~/.config/opencode/plugins/policy-inject/policy.md` as the stable deployment face.
- **Fail-open**: payload drift (no `system`, missing `sessionID`), read failures and an empty policy file are silently skipped — the server is never taken down; an unknown ctx shape (no `session.hook`) registers nothing.
- **Kill switch**: `POLICY_INJECT_OFF=1` → zero hooks registered (sibling-plugin exemption discipline).
- **Verification**: `bash tests/policy-inject-selftest.sh` (verbatim policy file, inject semantics, kill switch, read-at-inject drift, symlink deployment form).
