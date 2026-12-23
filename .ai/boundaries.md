# Boundary Rules

**Applies to:** every project. Trust domain, authority planes, and package boundaries do not vary by language.

## Trust Domain & Access Control

- **Single `Account` trust domain**: all Human/Agent `User`s, `Workspace`s, `Conversation`s, `Executor`s, credentials, and usage live in one `Account`. There is no multi-tenant isolation layer.
- **Workspaces**: mandatory container for `Conversation`s, `Run`s, and `InferenceRequest`s. Each non-deleted Workspace has one active same-Account Human `owner` and `access_mode ∈ {account_wide, private}`. Suspending an owner leaves their private Workspaces inaccessible until reactivation; removing a Human is blocked until non-tombstoned owned Workspaces are transferred or deleted. Humans resolve via owner-or-`account_wide`; Agents derive data access solely from their active Human `steward`. Agent-created Workspaces freeze `agent_identifier` at creation (fencing writes from other Agent identifiers; Human-created rows have `nil`), exposing only boolean dedication flags publicly. Only the active Human owner manages Workspace settings and per-Agent messaging policy (`public | private`).
- **Conversation access**: under Workspace access, each Conversation carries `access_default ∈ {full, read, none}` (born `full`) plus named per-principal entries (`PUT …/access` whole replacement; creator and answerer are `full` by derivation with no Workspace-owner or system bypass). `Conversation.readable_by` conceals `none` as `404` across every member-plane surface before `writable_by?` refuses `read` writes with `not_authorized`. Kernel-owned writes and completion mail (`Input::KERNEL_ORIGINS`: `task_result`, `child`) never consult member-plane ACLs.
- **Executor binding & three credential planes**:
  - `Executor` (`agent`, `runner`, `tool_provider`) is a delivery address, not a principal: it claims/commits only tasks addressed to it while each task freezes its own Agent execution principal.
  - Authority comes strictly from `(principal kind, mint-frozen credential plane)`: **Platform** (`/api/v1` for Humans; `/api/v1/admin` requires live owner/admin), **Member** (`/agent_api/v1` data/work resources; Agent Users never gain Platform authority), and **Executor transport** (`/agent_api/v1/executor/**` inbox, claims, commits, operations, progress, captures, and Cable only). An application may serve both `agent` and `runner` roles on one address/transport (`application_owner` shared with same-steward named Agents) without lending its member bearer to transport.
- **Untrusted content**: LLM outputs, tool results, external ingress payloads, and user-supplied files/JSON are untrusted regardless of which connector relayed them (`.ai/security.md`).

## Threat-Model & Portability Gate

- Before adding a security mechanism or reporting a vulnerability, state the **asset, attacker, capability, trust boundary, and distinguishing test**.
- The user's host environment, deliberately installed packages/plugins, sibling processes under an existing daemon lock, and the deployment operator are **trusted**. Do not add runtime SHA/fingerprint checks, host MAC/serial/inode gates, or sidecar locks against them; supply-chain integrity belongs at release/install boundaries.

## Design Expansion Gate & One Implementation Per Mechanism

- Satisfy reachable product behavior with the smallest set of existing domain entities, Rails/PostgreSQL mechanisms, and owners (`docs/review-precedents.md`).
- Before adding a table, persisted lifecycle/status, lock rank, sweep, or protocol surface, argue against its necessity: name the concrete reachable requirement, consumer, and failing test that existing mechanisms cannot express. If an accepted contract genuinely requires an unapproved boundary expansion, **stop and obtain user approval** before changing schemas or public contracts.
- **One implementation per mechanism**: unify duplicate maps, queues, serializers, result types, or guards unless an explicit semantic difference is documented.
- **Convergence over ceremony**: multi-writer flows (retries, claims, reapers) require a written convergence contract; rare administrative overlaps whose database abort rolls back cleanly with intact invariants may surface an ordinary `500` without bespoke locks or rescue shims.

## Kernel vs. Agent & Administration Boundaries

- **Mechanism vs. policy**: Nexus owns general primitives (`Conversation`, `Run`, `InferenceRequest`, compaction, memory, messaging, prompt assembly, glob-based tool approval, stores, task inbox, catalog overlays, metering, recovery). Applications (`rho` or custom agents) own prompt meaning, presets, model selection/routing, chat UX, and commercial tiers. Nexus never dials into executors or carries continuous WebRTC media; executors poll outbound HTTP (`docs/architecture/nexus-task-graph-and-inbox.md`).
- **Saved tool approval**: A Human steward may edit their active Agent's saved approval mode in the console. Application declarations may replace that mode, and inline declarations supply the mode for their own execution. Accepted work retains its captured mode.
- **Administration scope**: Nexus deployment upgrades cover Nexus and its worker processes only — never agent installations. Administrators manage Account-global providers/models, cost unit, retention, Human users, per-Human aggregate usage summaries and independent `monthly | total` `cost_limit` ceilings, aggregate platform usage rollups, and Agent steward reassignment, remove/restore, or bulk erasure of fully drained removed Agents (`docs/architecture/nexus-human-console.md`). Erasure keeps an attribution tombstone and historical work, terminally revokes the application address, excludes the Agent from management/reconnect lookups, and releases only its registration identifier. Administrators never inspect per-member conversations, credentials, or per-Agent activity; Human stewards alone manage their Agents' API keys, MCP connections, and per-Agent `monthly | total` cost limits, and Runner managers (`user_private | account_wide`) alone control their machines.

## Mutation Topology & Lifecycle Convergence

- **Immutable bindings by default (`attr_readonly`)**:
  1. *Creation-frozen* (default for owner/account/creator/executor FKs, `public_id`, STI/scope tags).
  2. *Transition-written capture* (`nil → value` once, e.g. `DeviceAuthorization` connect pointers, `RefreshToken#superseded_by_id`).
  3. *Sanctioned management escape hatches*: `users.steward_id`, `workspaces.owner_id` (and future `runners.manager_id` once chartered).
- **Two-phase lifecycle cuts**: the synchronous transaction atomically flips the authority fence (`status`, `authority_generation`, `managed_resource_shutdown_generation`, `credential_epoch`, `revoked_at`, or one indexed guarded set `UPDATE` on owning rows); collateral stopping, reaping, and cascade cleanup drain asynchronously in bounded batches. Agent removal immediately fences member/executor credentials and force-stops related work asynchronously; Human removal advances `managed_resource_shutdown_generation` so non-Agent executors reconcile in-flight claims before epoch fencing, surviving Human restore.

## In-Flight State, Pre-Release Posture & Public Identifiers

- **Breaking state changes**: unfinished in-flight work whose shape changed fails closed and regenerates via ordinary retry/re-plan (no state-machine migrations); historical captures render tolerantly without crashing.
- **No pre-release shims, keep unwired public surfaces**: refactor writers, readers, SDKs, tests, `.ai/**`, and `guides/` together without legacy aliases. Conversely, a complete, documented public API/command with no internal caller yet is an **unwired public capability**, not dead code — never delete it as unused.
- **Public identifiers**: expose sortable UUIDv7 `public_id`s (PG 18 `uuidv7()`, PG 17 `pg_uuidv7`, or `SecureRandom.uuid_v7`) on every external, executor, and audit surface; internal `bigint` IDs may ride only inside opaque signed framework tokens (`generates_token_for`, GlobalID mailer args).
- **Package & E2E boundaries**: top-level projects build/test independently; SDK HTTP clients load without optional realtime dependencies; E2E acts/asserts strictly through public APIs (`e2e/AGENTS.md`).
