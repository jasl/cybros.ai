# Code Review Principles

**Applies to:** every project. Cite the target project's own rules and concrete `file:line` capture from this checkout. Historical case rulings and negative examples live in `docs/review-precedents.md`.

## Review Layers & Minimal-Fix Discipline

- Review in order: (1) scope/intent & architecture fit, (2) blockers (regressions, security/data-integrity/boundary violations, unapproved Design Expansion Gate breaches, >800-line touched source files, missing tests for changed behavior), (3) concrete maintainability improvements, (4) labeled nitpicks. Answer merge readiness with a direct yes/no backed by fresh evidence.
- When reviewing an uncommitted worktree, inspect all in-scope staged, unstaged, and untracked files directly (git index state alone is not a defect).
- **Minimal fix**: change only what a verified finding condemns. Do not restyle working code, invent compliance/SBOM machinery beyond `LICENSE`/`NOTICE` parity, or weaken/delete a guard or pinning test to make a change pass. Overruling a `test/code_style/` guard requires updating the written contract and guard together.
- Verify framework semantics from the installed Rails/gem version rather than memory; redundant wrappers around verified Rails defaults are deletion candidates, and standard Rails conventions are not findings without a concrete failure path.
- Judge IO/resource lifetimes by their documented ownership contract (caller-owned vs `yield` + `ensure` wrapper). For protocol changes under `nexus/vendor/simple_inference/lib/simple_inference/protocols/**`, update golden/behavior tests when wire behavior moves without adding `WIRE_REVISION` pins.

## Materiality, Concurrency, And Capture Gates

A candidate finding is reportable **only** when it clears all applicable gates below:

1. **Production reachability gate**: name the supported production input/API/job path and wrong outcome. Deliberately malformed/out-of-range inputs (`1e400`) that roll back cleanly, unhandled non-JSON `5xx` bodies, shallow Ruby `.freeze`, coarse NTP skew on 24h TTLs, bounded stats without a UI reader, unpromised Ractor support, synthetic secrets in local test output, and unmeasured full-row bounded JSONB loads are non-findings (`docs/review-precedents.md`).
2. **Concurrency materiality gate**: before reporting a race or stale read, establish (a) a natural first-party workflow overlap, (b) realistic operational cadence/window (not merely a forced test barrier), and (c) an unsafe durable state or duplicate irreversible effect not explainable as a valid serial order. Rare admin overlaps that abort and roll back cleanly to `500` are non-findings.
3. **Serial-order authority gate**: review low-frequency authority changes (suspend/remove, steward/owner transfer, token/epoch revoke) by **final durable state + dominant fence** (`status` + `authority_generation`, `managed_resource_shutdown_generation`, `credential_epoch`), not commit timestamps.
4. **Lock-order & implicit FK gate**: for any diff opening transactions, taking row locks, or inserting/updating FKs under held locks, verify table order against `test/test_helpers/lock_order_test_helper.rb` and implicit `FOR KEY SHARE` parent edges (`docs/architecture/nexus-lock-edges.md`).
5. **Identity-layer precision**: findings touching agents/executors/credentials must distinguish the program, `Agent` User, `Executor` address/kind, credential plane (`platform | member | executor_transport`), and Task execution principal.
6. **Deferral & sweep respect**: work deferred in `docs/plans/DEFERRALS.md` or left open by the user is not a missing-feature defect unless new code contradicts its constraints. When retiring a design, sweep stale claims and paraphrases across code comments, `.ai/**`, and `guides/`.
