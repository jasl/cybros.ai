# AGENTS.md — sdks

Entry point for `sdks/ruby` (`cybros_agent`), `sdks/typescript` (`@cybros/agent`), and `sdks/rust` (`cybros-agent`). Read the root `AGENTS.md`, `.ai/repository.md`, `.ai/boundaries.md`, and `.ai/security.md`.

## Shared SDK Invariants

- **Protocols, never storage**: SDKs wrap HTTP, OAuth/Device Flow, and realtime protocols with zero local files, directories, or credential vaults; consuming applications supply persistence ports.
- **Three credential planes**: Member (`/agent_api/v1`), Executor transport (`/agent_api/v1/executor/**`), and Platform (`/api/v1`) stay strictly separated across all three languages, with identical wire keys, execution ownership, and recovery semantics. Note: `POST /api/v1/admin/users/{user_public_id}/removal` is intentionally absent from typed SDK resources (`cmctl` owns it).
- **Optional realtime isolation**: synchronous/HTTP imports must load cleanly without optional realtime dependencies (`async-websocket` in Ruby, `/realtime` entry point in TypeScript, `realtime` Cargo feature in Rust).
- **Transport discipline**: disable redirects and automatic hidden retries; enforce finite connection/request/body budgets; mask interrupts across credential wire-and-persist ceremonies; tolerate non-JSON `5xx` responses without crashing before status inspection.
- **Contract parity**: pin wire shapes against `contracts/nexus/v1/*.json` and `guides/reference/`.

## Per-SDK Toolchains & Verification

- `sdks/ruby` (`httpx` runtime dep): `bundle exec rake && bundle exec rake build` (Minitest, RuboCop, RBS validation/conformance).
- `sdks/typescript` (Node.js 24 & 26, `pnpm`, native `fetch`, strict ESM — does **not** use Bun): `pnpm install --frozen-lockfile && pnpm run check` (build, `tsc`, Vitest, `node --test`, package smoke).
- `sdks/rust` (`tokio`, `reqwest`, MSRV `1.88.0`): `bin/ci` (`cargo fmt`, `clippy --all-features -D warnings`, `cargo test` with/without `realtime`, `cargo doc`, `cargo +1.88.0 check`, `cargo package`, `bin/package-smoke`).
