# CI And Verification Principles

**Applies to:** every project, `.github/workflows/ci.yml`, and `.gitlab-ci.yml` (keep bounded checks aligned across both pipelines).

## Selecting Verification Scope

- Select checks from **actual changed behavior, owning modules, and affected callers**: start with the smallest distinguishing test, then run applicable lint/type/architecture/contract checks.
- A scoped slice is done when its targeted checks (and small cross-project integration journey, if crossing boundaries) pass. Reserve full package suites and full E2E runs for whole-system/release acceptance or explicit user requests; state reason and cost before launching broad suites.
- **Unrelated failures**: record the command, failing case, error, and why it is unrelated; never repair unrelated fixtures or widen scope just to make everything green.
- Documentation-only edits need link/build verification (`guides` `bun run build`) and root hygiene, not app/E2E suites.

## Canonical Local Commands (run from target directory)

- **Root hygiene**: `git diff --check && ruby bin/lint-eof`
- **`nexus/`**: full gate is `bin/ci` (`nexus/config/ci.rb`). Focused checks:
  - Lint & arch: `bin/rubocop -f github`, `bundle exec archspec check`, `bin/brakeman --no-pager -q`, `bin/bundler-audit`, `bin/rails zeitwerk:check`, `env RAILS_ENV=test bin/jobs check`
  - Frontend & i18n: `bun run lint:js`, `bun run test:js`, `bun run build`, `bun run build:css`, `bundle exec ruby test/configuration/locale_catalogs_test.rb`
  - Contracts & tests: `env RAILS_ENV=test bin/rails openapi:check`, `bin/rails test <files>`, `env PARALLEL_WORKERS=1 bin/rails test:system`
- **`nexus/vendor/simple_inference/`**: `bundle exec rake`
- **`sdks/ruby/`**: `bundle exec rake && bundle exec rake build`
- **`sdks/typescript/`** (Node 24 & 26, `pnpm` — never Bun): `pnpm install --frozen-lockfile && pnpm run check`
- **`sdks/rust/`**: `bin/ci` (includes `cargo +1.88.0 check --locked --all-features` and `bin/package-smoke`)
- **`agents/rho/rho/`**: `bundle exec rake && bundle exec rake build` (plus `RHO_INSTALL_TEST_OFFLINE=1 ./install/test/run.sh` from root when touching installer paths)
- **`agents/rho/<other-gem>/`**: `bundle exec rake && bundle exec rake build` (`agents/rho/rho-dev` runs `bundle exec rake` only — never packaged)
- **`cmctl/`**: `bundle exec rake && bundle exec rake build`
- **`guides/`**: `bun install --frozen-lockfile && bun run build` (VitePress build + dead-link check)
- **`e2e/protocol/` & `e2e/products/`**: `bundle exec rake smoke_harness_test smoke rubocop` (`e2e/protocol` must pass without `agents/rho/**`; WebRTC: `bundle exec rake realtime`)

## Isolation & Verification Records

- **Never run concurrent Rails DB test commands** (`db:test:prepare`, `bin/rails test`, `test:system`) against the same database, and scale `PARALLEL_WORKERS` to local PostgreSQL lock capacity when needed.
- CI and default local suites run 100% offline without real provider keys; `RAILS_ENV=development E2E_LIVE=1` is strictly on-demand local diagnostics.
- Report what was verified, why, results, and any unverified scope or unrelated failures honestly without implying full-suite/E2E completion from a targeted run.
