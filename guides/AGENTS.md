# AGENTS.md — guides

Entry point for `guides/` (the public Cybros website, progressive manuals, and normative API reference). Read the root `AGENTS.md`, `.ai/repository.md`, `.ai/guides.md`, and `.ai/frontend.md` (*JavaScript Toolchain* and *Surface Principles*).

## Key Rules

- **Normative contract**: `guides/reference/` owns every public HTTP/OAuth route, request/response field, status code, error code, and limit (`nexus/test/code_style/route_docs_test.rb` fails if any `/agent_api/v1` or `/api/v1` route is undocumented). Describe only shipped behavior outside `guides/overview/roadmap.md`.
- **Self-contained & leak-free**: never link into `docs/` or package `README.md` files, and never cite internal plan/phase/decision labels.
- **Bilingual parity**: author English source pages first, then keep `guides/zh/` mirrored at identical relative paths.
- **Verification** (run from `guides/` using Bun explicitly): `bun install --frozen-lockfile && bun run build` (compiles VitePress, checks every internal link, and generates `llms.txt`, `llms-full.txt`, and Markdown exports).
