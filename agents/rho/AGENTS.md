# AGENTS.md — agents/rho

Entry point for work under `agents/rho/**`. Read the root `AGENTS.md`, `.ai/repository.md`, `.ai/boundaries.md`, and `.ai/rho.md`.

Nexus-only modules (`backend-rails.md`, `database.md`, `api.md`, `jobs.md`, `patterns.md`, and `frontend.md`'s *Nexus Stack*) do **not** apply here; `.ai/security.md` (local credentials/HTTP/shell) and `.ai/frontend.md` (*JavaScript Toolchain* and *Surface Principles*) **do** apply. Consult `docs/architecture/rho-presets-and-bots.md` when touching Presets, Bots, Subagents, fallback inheritance, MCP exclusions, or `webui_access` auth.

## Automated Guards & Verification

- **Core & daemon static guards** (`agents/rho/rho/test/code_style/`):
  - `core_surface_test.rb` & `context_surface_test.rb` (`Rho::Core` and `Rho::Daemon::Context` surface discipline)
  - `extension_boundary_test.rb` (no process-global reads or internal state leaks across extensions)
  - `lineage_lock_test.rb`, `environment_record_test.rb`, `shipped_hints_test.rb`
- **Per-gem verification** (run from the touched gem directory):
  - `agents/rho/rho`: `bundle exec rake && bundle exec rake build` (tests, RuboCop, RBS validation against SDK + `rho-env`, `install:check`)
  - Distributable extensions (`rho-env`, `rho-webui`, `rho-codemode`, `rho-ingress-telegram`, `rho-mcp`, `rho-browser`, `rho-web-tools`, `rho-acp`, `rho-acp-client`): `bundle exec rake && bundle exec rake build` (`rho-env`, `rho-webui`, and `rho-ingress-telegram` also run Bun JS tests)
  - `agents/rho/rho-dev` (source-only development verbs, never distributed): `bundle exec rake` only (no `rake build`)
