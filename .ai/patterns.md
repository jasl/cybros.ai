# Nexus Pattern Index

**Applies to:** `nexus/` — approved Rails/domain patterns and their adoption limits. Owning modules (`backend-rails.md`, `database.md`, `api.md`, `jobs.md`, `security.md`, `frontend.md`, `testing.md`, `boundaries.md`) govern all constraints.

## Approved Patterns

| Pattern | Nexus application |
| --- | --- |
| Trait concerns around rich models | Model-specific modules under `app/models/<model>/`; shared host traits (`EventHost`, `InputHost`, `StoreHost`, `PublicIdentified`) in `app/models/concerns/`. |
| Nested singular verb resources | Scoped parent loading (`404` on parent mismatch) + singular command controllers (`api.md`, `nested_resource_verbs_test.rb`). |
| Explicit execution context | Set `Current` once per request; pass explicit records/IDs into jobs, channels, and async boundaries (`jobs.md`). |
| Durable `EventHost` narration + hints | Persist `EventItem` rows in the mutation transaction (flushed last for cursor lock order); Cable frames and wakes are droppable hints; REST replay is truth. |
| Aggregate morphs + targeted streams | Prefer Turbo `morph` + `scroll: :preserve` on live work pages (`frontend.md`); reserve targeted streams for incremental UI. |
| Append-only receipts + rollups | Immutable `UsageRecord` inserts + `SKIP LOCKED` spend/bucket settlement (`database.md`, `docs/architecture/nexus-lock-edges.md`). |
| Show-once secret reveal | PORO secret generator + salted digest storage + non-cacheable response or expiring `MessageVerifier` reveal (`security.md`). |
| Guarded `UPDATE` transitions | Single guarded SQL transition (`0` rows updated = lost race) or explicit `lock_version` CAS (`database.md`). |
| Sliding-window rate limiting | Shared `429` mapping with production counters in Solid Cache on the primary database — never introduce Redis for basic throttling. |
| Fixtures-first behavior tests | Small canonical fixture world + real integration/system journeys (`testing.md`). |

## Excluded Shapes

- `default_scope` soft deletes, multi-tenant/multisite layers, settings god-objects, `*_custom_fields` EAV tables, `method_missing` dynamic finders, or competing service/result conventions.
- Parallel Grape/GraphQL stacks, ActiveModelSerializers/Jbuilder view templates, feature flags in hot domain paths, replica-routing logic in models, or Redis heartbeat infrastructure.
- Delivery leases/heartbeats or competitive polling loops duplicating Nexus's single `Claim-Token` + task-deadline inbox protocol (`docs/architecture/nexus-task-graph-and-inbox.md`).
