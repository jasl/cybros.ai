# Cybros Agent Instructions

**Applies to:** every project; individual modules declare narrower scope where applicable.

Root and nested `AGENTS.md` files route coding agents to the minimum high-signal rules for each task. Keep one primary home per fact class, update rules in place, and leave historical migration/revision narratives to Git history.

## Four-Tier Architecture

1. **Tier 0 — Always-Read Core (`AGENTS.md`, `.ai/repository.md`, `.ai/boundaries.md`)**: universal domain vocabulary, monorepo map, Ruby idioms, trust/credential planes, and architectural gates.
2. **Tier 1 — Subproject Entry Points (`<project>/AGENTS.md`, `.ai/rho.md`)**: local boundaries, static code-style guards, and verification commands for `nexus/`, `agents/rho/`, `sdks/`, `e2e/`, `guides/`, `cmctl/`, and `install/`.
3. **Tier 2 — Topic Guardrail Modules (`.ai/*.md`, target ≤ 220 lines each)**: cross-feature rules for `backend-rails`, `patterns`, `database`, `api`, `jobs`, `security`, `frontend`, `testing`, `review`, `ci`, `guides`, `git`, `nexus`, and `rho`. Mechanical style/layering/lock-order laws belong in RuboCop, `Archspec`, `test/code_style/*`, and `test/lock_order/*` — prose states the principle and cites the guard.
4. **Tier 3 — On-Demand Manuals & Normative Wire Contracts**:
   - **`guides/reference/` & `contracts/nexus/v1/`**: normative public HTTP/OAuth routes, payloads, status/error codes, and cross-SDK fixtures (enforced by `RouteDocsTest` and `openapi:check`). Guide procedures live under `guides/{get-started,use,build,runners,operate}/`.
   - **`docs/architecture/` & `docs/review-precedents.md`**: internal contributor manuals for specific Nexus and `rho` subsystems and historical review non-findings (`docs/README.md`). Public manuals and source comments never cite `docs/`.
   - **`docs/plans/DEFERRALS.md` & `guides/overview/roadmap.md`**: unimplemented accepted design intents — never interleaved as live behavior in `.ai/`.

## Module Index

- `repository.md`: naming, monorepo map, shared Ruby style, dev/test placement, research cache.
- `boundaries.md`: `Account` trust domain, credential planes, kernel vs agent ownership, lifecycle/mutation topology, threat-model & expansion gates, UUIDv7 IDs.
- `nexus.md`: cross-cutting Nexus kernel invariants and pointers to `docs/architecture/nexus-*.md`.
- `rho.md`: `agents/rho` architecture, configuration, extension, WebUI, and Bot/Preset guardrails.
- `backend-rails.md` & `patterns.md`: Nexus Rails layering, concerns, services, closed shapes, logging, and recipe limits.
- `database.md`: schema/fold policy, migrations, bounded discovery plans, 5-rung lock ladder, implicit FK edges.
- `api.md`: REST verb/status doctrine, controllers, Strong Parameters, presenters, pagination/SSE.
- `jobs.md`: execution hosts, shallow Active Job shells, keyset continuation/recovery, failure handling.
- `security.md`: default-deny auth, OAuth domain separation, `StateFile` safety, secrets/KDF, outbound HTTP, SSRF/shell/HTML/LLM rules.
- `frontend.md`: Bun toolchain, accessibility/i18n surface principles, Nexus Hotwire/Tailwind Plus Catalyst UI Kit stack.
- `testing.md`: Minitest fixtures-first behavior tests, system viewports, E2E contract rules.
- `review.md`: reachability, concurrency materiality, serial-order authority, and evidence-capture gates.
- `ci.md`: verification scope selection, per-project commands, DB isolation, CI alignment.
- `guides.md` & `git.md`: VitePress documentation rules and Git branch/commit hygiene.
