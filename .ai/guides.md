# Guides Principles

**Applies to:** `guides/` — the public website, progressive manuals, and normative API reference (`guides/AGENTS.md`).

## Scope, Structure, And Self-Containment

- **Marketing vs. technical manuals**:
  - *Positioning pages* (`index.md`, `product/`, `use-cases/`, `compare/`, `enterprise/`): custom `layout: page` surfaces; even here, state only shipped capabilities as current and keep planned work on `overview/roadmap.md`.
  - *Progressive manuals & reference* (`docs/`, `overview/`, `get-started/`, `use/` for `rho`, `build/`, `runners/`, `operate/`, `reference/`): keep the two onboarding tracks distinct (`Nexus + rho` bundle vs building a custom agent). Each fact has one primary home; link rather than duplicate.
- **Self-contained public text**: never link into `docs/` or package `README.md`s, and never cite internal specs, phases, or decision numbers (`agents/rho/**` GitHub source links are allowed only as worked developer examples).

## Page Shapes & Voice

- **Task pages (~150 lines max)**: action title, lead paragraph naming what/when, concrete steps or compact phrase-cell tables, and a short `Next` list; split by task rather than deep headings when longer.
- **Reference resource pages** (`guides/reference/<family>/<resource>.md`): lead naming resource + plane, `Routes` block with `VERB /path` on its own line (matched by `nexus/test/code_style/route_docs_test.rb`), then per-operation `Endpoint`, `Request`, `Response`, `Status codes` (plus `Authentication` when departing from family defaults), followed by lifecycle/feeds/retention. Before rewriting a reference page, inventory every route, status, field, limit, and error code so zero wire facts drop; verify `#anchor` links manually when renaming headings.
- **Voice**: plain present tense ("You", "Nexus", "`rho`", "the runner", "the model"); plain noun/verb headings without metaphors, questions, or em-dash subtitles; canonical glossary terms (`Cybros`, `Nexus`, `rho`, `Agent`, `Runner`, `Tool provider`, `Conversation`, `Run`, `Task`).

## Navigation, Build, And Languages

- Register new pages in `guides/.vitepress/config.mts` using relative `.md` links.
- Run under Bun (`bun install --frozen-lockfile && bun run build` for build, dead-link verification, `llms.txt` / `llms-full.txt`, and Markdown sidecars; keep frontmatter to `title` and `description` and avoid Vue interpolation in prose).
- Author English pages first, then mirror Simplified Chinese translations under `guides/zh/` at identical paths.
