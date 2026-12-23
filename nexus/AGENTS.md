# AGENTS.md — nexus

Entry point for work under `nexus/`. Read the root `AGENTS.md`, `.ai/repository.md`, and `.ai/boundaries.md` first, then `.ai/nexus.md`, `.ai/backend-rails.md`, `.ai/patterns.md`, and every applicable topic module (`database.md`, `api.md`, `jobs.md`, `security.md`, `frontend.md`, `testing.md`).

## Project Guardrails

- **Product-blind kernel**: zero concrete agent product names (`rho`, `Probius`, etc.), prompt meaning, or product routing policy in `nexus/app/**`.
- **Licensing**: O'Saasy License (`nexus/LICENSE.md`); commercial/SaaS concerns never enter the kernel.
- **Vendored inference**: `nexus/vendor/simple_inference` stays vendored; run `cd vendor/simple_inference && bundle exec rake` when touching it.
- **Subsystem manuals**: consult `docs/architecture/nexus-*.md` (`docs/README.md`) when modifying conversations/delegation, task graph/inbox, model plane/OAuth/billing, context/memory/compaction, lock edges, or the Human console.

## Catalyst UI requirements

Use the **Tailwind Plus Catalyst UI Kit** for every new or changed Nexus page, including public flows, Settings, Administration and error pages. Follow the [frontend rules](../.ai/frontend.md) for shared components, page patterns and email adaptations.

- Before changing the UI, read `~/git/catalyst-ui-kit/AGENTS.md`. Compare the relevant component in `typescript/` with its use in `demo/typescript/src/app/` inside that checkout. Match Catalyst’s layout, spacing, base typography, colors, borders and interaction states.
- Use `~/git/application-ui-v4/html/feedback/` only for the structure of inline alerts and empty states that Catalyst lacks. Keep Catalyst styling. Use Catalyst’s `alert.tsx` for modal confirmations.
- Reuse Nexus partials and adapt the design to semantic ERB, Rails forms, Tailwind CSS 4, native controls and Hotwire. Keep licensed source and demo assets out of the repository and build.
- Verify meaningful changes with Capybara at desktop (1400px) and mobile (390–500px) widths. Check keyboard access, light and dark appearances, and long labels in English and Simplified Chinese.

## Automated Architecture & Style Guards

Run and respect these executable laws rather than bypassing them:

- **Layering**: `bundle exec archspec check` (`nexus/Archspec.rb` — 1-way `interface → application → domain → support`, acyclic core, no `perform_now` in domain, no `ActiveRecord` in `lib/nexus`).
- **Static code-style guards** (`bin/rails test test/code_style`):
  - `closed_internal_shapes_test.rb` (no `.is_a?` / `respond_to?` / `String ===` / predicate `case when Class`)
  - `bang_twin_test.rb` (`!` requires a non-bang twin in scope)
  - `skip_before_action_allowlist_test.rb` (`only:` required on every `skip_before_action`)
  - `nested_resource_verbs_test.rb` & `route_docs_test.rb` (Agent API singular verb resources, PATCH-only member updates, every `/agent_api/v1` and `/api/v1` route documented in `guides/reference/`)
  - `advisory_lock_sites_test.rb`, `schema_round_trip_test.rb`, `stimulus_manifest_test.rb`
  - `node_state_machines_test.rb`, `run_narration_test.rb`, `settle_callers_test.rb`, `park_index_predicate_test.rb`
- **Lock-order & contract guards**:
  - `test/lock_order/*_test.rb` (`test/test_helpers/lock_order_test_helper.rb`)
  - `bundle exec ruby test/configuration/locale_catalogs_test.rb` (`en` / `zh-CN` catalog parity)
  - `bin/rails openapi:check` & `bin/rails test test/controllers/openapi_test.rb`
- **Full local pipeline**: `bin/ci` (`nexus/config/ci.rb`; run Rails tests and `PARALLEL_WORKERS=1 bin/rails test:system` sequentially, never concurrently against the same test DB).
