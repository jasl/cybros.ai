# AGENTS.md

## Pre-Implementation Gate

Before modeling, editing code, or changing contracts, read live copies of:

1. `.ai/repository.md` and `.ai/boundaries.md` (always required)
2. The nearest nested `<project>/AGENTS.md` for every touched directory
3. Every applicable topic module in `.ai/` below

Conversation summaries, memory, or earlier reads do not satisfy this gate.

## Subproject Entry Points

- `nexus/`: `nexus/AGENTS.md` + `.ai/nexus.md`
- `agents/rho/**`: `agents/rho/AGENTS.md` + `.ai/rho.md` (Nexus-only modules `backend-rails.md`, `database.md`, `api.md`, `jobs.md`, `patterns.md`, and `frontend.md` *Nexus Stack* do not apply there)
- `sdks/**`: `sdks/AGENTS.md`
- `e2e/**`: `e2e/AGENTS.md`
- `guides/**`: `guides/AGENTS.md` + `.ai/guides.md`
- `cmctl/`: `cmctl/AGENTS.md`
- `install/**`: `install/AGENTS.md`

## Topic Modules (`.ai/`)

- Nexus Rails structure, services, and logging: `.ai/backend-rails.md` + `.ai/patterns.md`
- Schema, migrations, SQL plans, and locking: `.ai/database.md`
- Public REST/OAuth/executor HTTP contracts and controllers: `.ai/api.md`
- Active Job, Solid Queue, and recovery sweeps: `.ai/jobs.md`
- Auth, credentials, OAuth, outbound HTTP, paths/shell, and LLM safety: `.ai/security.md`
- UI, Hotwire/Stimulus, Tailwind Plus Catalyst UI Kit, i18n, and Bun toolchain: `.ai/frontend.md`
- Unit, integration, system, and E2E testing: `.ai/testing.md`
- Code review, merge readiness, and materiality gates: `.ai/review.md`
- Local verification scope and CI pipelines: `.ai/ci.md`
- Branching, commits, and dirty-worktree discipline: `.ai/git.md`

Deep subsystem mechanics live under `docs/architecture/` (indexed in `docs/README.md`); normative wire shapes live under `guides/reference/`. Read them on demand when touching that surface.

## Non-Negotiables

- **Nexus UI** follows the Tailwind Plus Catalyst UI Kit across all public and signed-in pages. Catalyst takes precedence over Application UI. Follow the [Nexus UI requirements](nexus/AGENTS.md#catalyst-ui-requirements) and [frontend rules](.ai/frontend.md).
- **Scoped verification**: run targeted checks and relevant integration journeys for the actual change impact; record unrelated failures without expanding scope (`.ai/ci.md`).
- **Duck-typed, fail-fast Ruby**: normalize once at the parse boundary (`to_s`/`to_h`/`fetch`), guard once loudly, and trust internal closed shapes. Type probes (`.is_a?`, `respond_to?`, `case x when String`) are banned; `case ... else` is for closed unions only. Never delete a guard or pinning test merely to make a change pass (`.ai/repository.md`).
- **Threat-Model & Expansion Gates**: security findings and new tables/states/locks/protocols must name the concrete asset/requirement, boundary, and distinguishing test first; the user's host, installed packages, and deployment operator are trusted (`.ai/boundaries.md`).
- **Pre-release posture**: choose the clean design over compatibility shims; update writers, readers, tests, `.ai/**`, and `guides/` together. Unwired public capabilities are owed callers, never deleted as dead code (`.ai/boundaries.md`).
- **Single trust domain**: one `Account` holds all members, workspaces, executors, and usage; Workspace ACLs are collaboration features among trusted members, and `Executor` binding prevents work stealing rather than providing multi-tenancy.
- **Product-blind fat kernel**: Nexus owns general agent mechanisms; agents (`rho` or custom) own prompt meaning, presets, model routing, and product UX. `nexus/app/**` never branches on concrete agent product names.
- **One-way runtime dependency**: keep dev/test helpers minimal and prefer `test/**` or `e2e/**` (`ENV` provider-key import remains a supported deployment convenience); Nexus runtime never loads `test/**` or `e2e/**`.
- **Public identifiers**: expose sortable UUIDv7 `public_id`s at all external, executor, and audit boundaries — never internal `bigint` IDs. Run commands from the target subproject directory.
