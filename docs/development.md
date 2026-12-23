# Local development and verification

This guide is for contributors working on the Cybros monorepo itself. If you want to deploy or use Cybros, read the public guides under [`guides/`](../guides/docs/index.md) instead.

## Toolchain prerequisites

| Project / Surface | Runtime & Toolchain | Notes |
| --- | --- | --- |
| `nexus/`, `agents/rho/**`, `sdks/ruby/`, `cmctl/`, `e2e/**` | Ruby `4.0.10` (`.ruby-version`), Bundler `4.1.0` | Shared Ruby style and boundary rules live in [`AGENTS.md`](../AGENTS.md) and [`.ai/`](../.ai/README.md) |
| `nexus/` database & media | PostgreSQL 18+ (or PostgreSQL 17 with `pg_uuidv7`), `libpq`, `libvips` | Public IDs use sortable UUIDv7 |
| `nexus/` frontend & `guides/` site | Bun (`1.4.4` in CI) | Every frontend `package.json` script runs explicitly under `bun` |
| `sdks/typescript/` | Node.js 24 or 26, `pnpm` (pinned in `package.json`) | Independent Node toolchain; zero runtime HTTP dependencies |
| `sdks/rust/` | Rust stable (`1.99.1` pinned; MSRV `1.88.0`) | `rustfmt`, `clippy`, `tokio`, `reqwest` (`rustls`) |
| `agents/rho/rho-env` (`ripgrep`, `fd`), `rho-browser` (Playwright/Chromium) | Optional host tools for runner tests & browser extension | Checked by `rho doctor` |

## Booting Nexus and rho from source

### 1. Nexus (`nexus/`)

```sh
cd nexus
bin/setup
bin/dev
```

`bin/dev` starts the Rails web server (`http://localhost:3000`), Solid Queue job workers, the async `bin/model_runner` process, and Bun CSS/JS watchers. In local development and isolated tests, `admin@example.com` / `Passw0rd!` is the conventional local test account (never used in production or staging).

### 2. rho (`agents/rho/rho/`)

From a second terminal:

```sh
cd agents/rho/rho
bundle install
bundle exec exe/rho setup --nexus-url http://127.0.0.1:3000
bundle exec exe/rho server
```

In a source checkout, the development-only gem [`agents/rho/rho-dev`](../agents/rho/rho-dev/README.md) adds low-level inspection and conversational CLI verbs (`do`, `say`, `watch`, `graph`, `task`, `call_tool`, `fetch`, `skills`, …) that are excluded from shipped distributions.

### 3. Public website & documentation (`guides/`)

```sh
cd guides
bun install --frozen-lockfile
bun run dev
```

`bun run build` compiles the VitePress site, checks every internal link across marketing and documentation pages, and writes `/llms.txt`, `/llms-full.txt` and per-page Markdown exports into `.vitepress/dist/`.

## Selecting verification checks

Validate the actual scope of your change rather than running every full suite or paid evaluation after small slices (see [`.ai/ci.md`](../.ai/ci.md)):

- **Root hygiene** (from repository root):
  ```sh
  git diff --check
  ruby bin/lint-eof
  ```
- **Nexus (`nexus/`)**:
  - Focused tests: `bin/rails test test/path/to/file_test.rb`
  - Public route documentation guard: `bin/rails test test/code_style/route_docs_test.rb` (verifies every `/agent_api/v1` and `/api/v1` route is documented in `guides/reference/`)
  - OpenAPI 3.2 sync check: `bin/rails openapi:check` and `bin/rails test test/controllers/openapi_test.rb`
  - Static checks: `bin/rubocop -f github`, `bundle exec archspec check`, `bin/brakeman --no-pager`, `bun run lint:js`, `bun run test:js`
  - Full local pipeline: `bin/ci` (run Rails tests and `bin/rails test:system` sequentially, never concurrently against the same test database)
- **SDKs**:
  - Ruby (`sdks/ruby`): `bundle exec rake && bundle exec rake build` (tests, RuboCop, RBS validation)
  - TypeScript (`sdks/typescript`): `pnpm install --frozen-lockfile && pnpm run check`
  - Rust (`sdks/rust`): `bin/ci`
- **rho & extensions (`agents/rho/<gem>`)**: `bundle exec rake && bundle exec rake build` in each touched distributable gem (`bundle exec rake` only in `agents/rho/rho-dev`)
- **Operator CLI (`cmctl`)**: `bundle exec rake && bundle exec rake build`
- **Public site (`guides`)**: `bun install --frozen-lockfile && bun run build`
- **Cross-project E2E (`e2e/protocol` & `e2e/products`)**:
  - `e2e/protocol` exercises Nexus and the three SDKs with deterministic fake peers and zero `agents/rho` dependency (`cd e2e/protocol && bundle exec rake smoke`).
  - `e2e/products` exercises real `rho` and `rho-env` (`cd e2e/products && bundle exec rake smoke`).
  - Full E2E and paid model evaluations follow the [Evaluation runbook](evals-runbook.md).
