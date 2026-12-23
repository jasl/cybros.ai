# Repository Rules

**Applies to:** every project, including shared Ruby style.

## Scope And Naming

Treat each top-level directory as an independent project unless a change explicitly crosses boundaries.

- `Cybros` (`cybros.ai`) is the product/brand; the default installation display name is `Nexus` (`Setup.default_account_name`). `Nexus` / `nexus` names the kernel project and namespace; agent-facing protocol text calls it the `platform` unless a concrete resource name is clearer.
- Credential prefixes use `cybros` (`sk-cybros-api-v1`, `sk-cybros-session-v1`) and digest salts `cybros/<model>/<field>`.
- Tool names resolve to one authority across five sources: kernel (`nexus.memory.read` + wire alias `memory_read`), executor (`bash`, `read`), `rho-mcp` (`mcp__<server>__<tool>`), Nexus-managed MCP explicit callable names, and tool-provider overrides.
- Use identical domain nouns across models, storage, and APIs: `Conversation`, `Input`, `Turn`, `Variant`, `Run` (DAG execution), `InferenceRequest` (bounded direct model call), `Task` (unit of work; an inbox row is that task delivered to an executor — never an `Assignment`), `Executor`, and `Event`. A model invocation is an `Attempt`; a model round is one `ModelTask` in a `Run`.
- `AgentConfiguration` is a captured configuration value; an `Agent` (including a named Agent) is a persistent `User`-backed identity; a `Subagent` is a temporary execution in a child Conversation, never an alias for a named Agent or Bot. `Profile` is the caller's self-view API; `Session` names Human authentication (`Platform::Sessions`).
- Planning/phase labels (`Foundation`, `F1`) never appear in code, schema, routes, jobs, logs, or public docs. Public manuals and source comments stand on their own without citing `docs/`, plan files, or decision numbers.

## Active Projects

- `nexus`: Rails kernel, model gateway, and Human console (`nexus/AGENTS.md`, `.ai/nexus.md`; O'Saasy license in `nexus/LICENSE.md`; all other projects default to MIT).
- `agents/rho`: first-party Personal Superagent and Cowork/coding agent daemon, CLI, WebUI, runner environment, and extensions (`agents/rho/AGENTS.md`, `.ai/rho.md`).
- `sdks/ruby` (`cybros_agent`), `sdks/typescript` (`@cybros/agent`), `sdks/rust` (`cybros-agent`): protocol/client SDKs over the three credential planes with zero local persistence (`sdks/AGENTS.md`).
- `cmctl`: Human operator CLI over the Ruby SDK Platform client (`cmctl/AGENTS.md`). Note: `POST /api/v1/admin/users/{user_public_id}/removal` is deliberately omitted from SDK typed resources; `cmctl` and E2E JSON helpers are its consumers.
- `guides`: VitePress marketing site, progressive bilingual manuals, and normative API reference built under Bun (`guides/AGENTS.md`, `.ai/guides.md`).
- `e2e`: cross-project protocol (`e2e/protocol`) and product (`e2e/products`) acceptance harnesses (`e2e/AGENTS.md`).
- `install`: host/container/Compose/Dokploy installers and offline shell test suite (`install/AGENTS.md`).
- `contracts`: shared versioned JSON wire fixtures (`contracts/nexus/v1/*.json`) pinning Nexus and SDK parity.

## Global Ruby Style

Mechanical formatting (`Layout/EmptyLinesAroundAccessModifier: around`, double quotes, `diff_comma`, 2-space indent, `Style/MissingElse: case`, no `frozen_string_literal` comment) is enforced by each project's `.rubocop.yml`. Additional house rules:

- Prefer expanded conditionals over trailing guard clauses; an early return belongs only at the top of a nontrivial method.
- Order class methods first, then `initialize`, then public methods, then `private` methods, ordered top-down by invocation flow within each visibility section.
- Append `!` only when a non-bang twin exists in the same scope (`nexus/test/code_style/bang_twin_test.rb`), never merely to signal mutation.
- Normalize external/wire input once at the parse boundary (`to_s`, `to_h`, `fetch`, keyword arguments — never `options = {}` bags), apply one loud guard, and trust the value downstream.
- Class/type probes (`.is_a?`, `.kind_of?`, `.instance_of?`, `.respond_to?`, `Class === x`, or disguising a type check as `case x when String`) are banned (`nexus/test/code_style/closed_internal_shapes_test.rb`). Where a constructed union's variant *is* the domain branch (such as a `Refusal` or tagged result), use Ruby pattern matching (`return policy if policy in Refusal`, `case answer in Veto ... in Rewrite(...)`).
- Closed boundary/wire values use `Data.define` (with `from_h` as one-time ingestion normalizer, never passing raw Hashes internally). Mutable single-fiber/thread handles that never cross a boundary use `Struct.new(..., keyword_init: true)` rather than rebuilding a `Data` on every stamp.
- Comments explain non-obvious invariants, ownership boundaries, or trade-offs verified against current readers/writers; put history in commit messages.

## Design Direction & Working Rules

- Prefer convention over configuration: define defaults once at the owning boundary and author only meaningful overrides.
- Ground every change in the live checkout, active public contracts (`guides/`), and current user instructions. Reconcile stale contract prose before coding; revise `guides/` and `.ai/` in the same change whenever reachable behavior or boundaries move.
- Run commands from the target subproject directory; preserve unrelated dirty work (`.ai/git.md`). Touching root shared files (`AGENTS.md`, `.ai/*`, `.editorconfig`, CI configs) affects all projects.
- Supported dev/CI hosts: macOS and Linux (Ubuntu 24.04+). Shared local-only test login: `admin@example.com` / `Passw0rd!` (never in production, staging, or public demos).

## Development, Test Placement, And Research Cache

- Keep development/diagnostic code out of `nexus/app/**` where practical, preferring `test/**` or `e2e/**`. Environment-variable import of provider API keys is a supported self-hosted operator convenience (excluded during test runs); production transitions exercised by tests stay in production owners. E2E fake providers (`MockLLM`) run as separate processes under `e2e/support/**`, never as Nexus routes.
- Runtime dependency is strictly one-way: tests and E2E boot Nexus, while Nexus boot/runtime never loads or reads `test/**` or `e2e/**`.
- `references/` is an optional, untracked local research cache. Builds and tests must never depend on it; cite upstream URLs and versions when documenting adopted external behavior.
