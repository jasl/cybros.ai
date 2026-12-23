# Cybros internal development manual

This directory (`docs/`) is exclusively for contributors and coding agents developing, verifying, evaluating, and releasing the Cybros repository itself.

- **External product pages, user/operator manuals, SDK guides, and normative HTTP/OAuth contracts** live under [`guides/`](../guides/docs/index.md). Public documentation and source comments never link into `docs/`.
- **Cross-cutting architectural guardrails, coding laws, and subproject entry points** live in [`AGENTS.md`](../AGENTS.md), nested `<project>/AGENTS.md` files, and [`.ai/`](../.ai/README.md).

## Contributor workflow, release & review precedents

| Document | Scope |
| --- | --- |
| [Local development and verification](development.md) | Toolchain prerequisites (`Ruby 4.0.10`, `Bun 1.4.4`, PostgreSQL 18 / 17+`pg_uuidv7`, Node 24/26, Rust 1.88+), booting Nexus and `rho` from source, contract guards (`RouteDocsTest`, `openapi:check`), and scoped local verification |
| [Rolling release workflow](preview-release.md) | Synchronizing reviewed snapshots to `jasl/cybros.ai`, multi-arch Docker image builds (`cybros-nexus`, `cybros-rho`, `cybros-updater`), runtime smoke checks, and upgrade notes |
| [Code review precedents and non-findings](review-precedents.md) | Concrete historical negative examples and verified non-findings supplementing [`.ai/review.md`](../.ai/review.md) |
| [Deferral ledger](plans/DEFERRALS.md) | Unimplemented accepted design intents (`standing goal`, `Notification` awareness, kernel capability capacity, multi-locale `rho` catalogs) and consumer-gated follow-ups |

## Internal subsystem architecture (`docs/architecture/`)

Read the relevant subsystem manual when modifying that domain's models, services, lock edges, or product policy:

| Document | Scope |
| --- | --- |
| [Nexus conversations, inputs, ACLs, and delegation](architecture/nexus-conversations-and-delegation.md) | Configuration capture, named Agents, `queue`/`steer`/`steer_now`, `SpeakerEnvelope`, Conversation ACLs, `ConversationLink`, `spawn`/`request`/`takeover`, Sides, Stop ownership |
| [Nexus task graph, approvals, executors, and inbox](architecture/nexus-task-graph-and-inbox.md) | DAG semantics, failure policies, task-scoped operations (`code`), approvals/asks, 5 tool sources, MCP imports, `RunnerEffects`, `Claim-Token` inbox & recovery sweeps |
| [Nexus model plane, OAuth, fallback, and metering](architecture/nexus-model-plane-and-billing.md) | Catalog overlays (`ModelProviderConfig`), Codex subscription OAuth state machine, bounded model fallback, `UsageRecord` & `UsageBudget` settlement |
| [Nexus context assembly, reasoning, memory, and compaction](architecture/nexus-context-memory-compaction.md) | `PromptTemplate`, cache prefix stability, native reasoning replay, uploads, `MemoryCollection` & CAS preconditions, prune/summarize compaction |
| [Nexus lock-order supplements and implicit FK edges](architecture/nexus-lock-edges.md) | Cross-row lock sequences, implicit PostgreSQL `FOR KEY SHARE` FK edges supplementing `lock_order_test_helper.rb`, and multi-DB reset caveats |
| [Nexus Human Console and Gateway surfaces](architecture/nexus-human-console.md) | Browser Session work console boundaries, 4 contextual navigation surfaces, rolling 7-day summaries vs exports, first-boot setup |
| [rho Presets, identities, fallback, MCP, and WebUI auth](architecture/rho-presets-and-bots.md) | Agent Presets, Main Agent vs Ingress Bots vs Subagents, `fallback_models` inheritance, MCP exclusions, `webui_access` & `sessionStorage` bearer |

## Internal engineering specifications (`docs/specs/`)

| Specification | Scope |
| --- | --- |
| [Nexus terminology](specs/nexus-terminology.md) | Canonical domain nouns across database tables, Ruby services, public REST payloads, and SDKs |
| [Multi-environment execution](specs/nexus-multi-environment.md) | Multi-Runner task targeting, frozen routes, `RunnerEffects`, checkpoint restoration, and deferred desktop-exclusivity boundaries |
| [Agent code orchestration (core)](specs/code-orchestration.md) | Language-neutral task-scoped operation specification (`operations`, `observation`, durability, cancellation, and conformance) |
| [Agent code orchestration (JavaScript binding)](specs/code-orchestration-javascript.md) | JavaScript authoring semantics consumed by `rho-codemode` |

## E2E gates & model evaluations

| Document | Scope |
| --- | --- |
| [Evaluation runbook](evals-runbook.md) | Running deterministic E2E gates (`e2e/protocol` and `e2e/products`), environment knobs, cost-stop thresholds, cache-hit floors, scorecards, and optional paid benchmark runs |
| [Container evaluations and installation journeys](evals-containers.md) | Isolated Docker container evaluations (Agents-on-Rails, Terminal-Bench) and installation verification journeys (`install_container`, `install_compose`, `install_host`) |

### Dated provider & capability evaluation records (`docs/evals/`)

Point-in-time verification captures and benchmark notes (historical evidence of tested revisions, not continuous CI gates):

- [OpenAI 6.2 reasoning replay (2026-11-21)](evals/openai-6-2-replay-2026-11-21.md)
- [Claude 5 reasoning & context switches (2026-11-21)](evals/claude-5-replay-2026-11-21.md)
- [Gemini 4 thought signatures (2026-11-20)](evals/gemini-4-replay-2026-11-20.md)
- [Provider multimodal verification (2026-11-21)](evals/provider-multimodal-2026-11-21.md)
- [OpenRouter route refresh (2026-11-21)](evals/openrouter-2026-11-21.md)
- [Jev decision workload via OpenRouter (2026-11-21)](evals/jev-2026-11-21.md)
- [Terminal-Bench historical report (2026-09-18)](evals/terminal-bench-2026-09-18.md)

## Subproject component READMEs

- **Kernel & Operator CLI**: [`nexus/README.md`](../nexus/README.md), [`nexus/vendor/simple_inference/README.md`](../nexus/vendor/simple_inference/README.md), [`cmctl/README.md`](../cmctl/README.md)
- **rho & Extensions**: [`agents/rho/README.md`](../agents/rho/README.md), [`rho`](../agents/rho/rho/README.md), [`rho-env`](../agents/rho/rho-env/README.md), [`rho-webui`](../agents/rho/rho-webui/README.md), [`rho-codemode`](../agents/rho/rho-codemode/README.md), [`rho-ingress-telegram`](../agents/rho/rho-ingress-telegram/README.md), [`rho-mcp`](../agents/rho/rho-mcp/README.md), [`rho-browser`](../agents/rho/rho-browser/README.md), [`rho-web-tools`](../agents/rho/rho-web-tools/README.md), [`rho-acp`](../agents/rho/rho-acp/README.md), [`rho-acp-client`](../agents/rho/rho-acp-client/README.md), [`rho-dev`](../agents/rho/rho-dev/README.md)
- **SDKs**: [`sdks/ruby/README.md`](../sdks/ruby/README.md), [`sdks/typescript/README.md`](../sdks/typescript/README.md), [`sdks/rust/README.md`](../sdks/rust/README.md)
- **Installers & E2E**: [`install/README.md`](../install/README.md), [`install/stack/README.md`](../install/stack/README.md), [`install/docker/README.md`](../install/docker/README.md), [`install/dokploy/README.md`](../install/dokploy/README.md), [`e2e/README.md`](../e2e/README.md), [`e2e/protocol/README.md`](../e2e/protocol/README.md), [`e2e/products/README.md`](../e2e/products/README.md)
