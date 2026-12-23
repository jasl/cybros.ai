# AGENTS.md — e2e

Entry point for `e2e/protocol`, `e2e/products`, and `e2e/support`. Read the root `AGENTS.md`, `.ai/repository.md`, `.ai/boundaries.md`, `.ai/testing.md`, and `.ai/ci.md`. Runbook details live in `docs/evals-runbook.md` and `docs/evals-containers.md`.

## Harness Boundaries

- **Public-API-only actions & assertions**: E2E drives and asserts strictly through public HTTP/WebSocket/CLI/browser surfaces; direct DB or process inspection is permitted solely for diagnostic explanation on failure, never to set up or pass a test.
- **Lane separation**:
  - `e2e/protocol`: exercises Nexus + Ruby/TypeScript/Rust SDKs with deterministic fake peers and **must pass with `agents/rho/**` absent** (CI moves `agents/rho` out of tree during protocol smoke).
  - `e2e/products`: exercises real `rho` / `rho-env` processes, filesystems, checkpoints, and browser/CLI surfaces. `e2e/support` stays independent of `rho`.
- **Fake providers & DB isolation**: `MockLLM` (`e2e/support/mock_llm/**`) runs as an external spawned process, never mounted inside Nexus. Launch Nexus with isolated `RAILS_DB_URL_BASE` (covering `primary`, `queue`, and `cable` roles), runtime dirs, and `HOME` so supported defaults can never touch a non-E2E database.
- **No development-tool productization**: keep harnesses small and offline by default; paid real-provider runs (`RAILS_ENV=development E2E_LIVE=1`) are explicit on-demand diagnostics, never CI gates, and raw transcripts/ledgers remain untracked.

## Verification

- Run targeted journey files during slice work rather than full groups.
- Smoke gates: `cd e2e/protocol && bundle exec rake smoke_harness_test smoke rubocop` and `cd e2e/products && bundle exec rake smoke_harness_test smoke rubocop` (WebRTC lane: `bundle exec rake realtime`).
