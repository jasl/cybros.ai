# Nexus lock-order supplements and implicit FK edges

Explicit row-lock acquisition order in `nexus/` is enforced mechanically by [`nexus/test/test_helpers/lock_order_test_helper.rb`](../../nexus/test/test_helpers/lock_order_test_helper.rb) (`FOUNDATION_LOCK_LADDER` and `MODEL_WORK_LOCK_LADDER`) and the suites under `nexus/test/lock_order/*_test.rb`. Do not maintain a duplicate prose rank list.

This document records the **cross-row locking sequences and implicit PostgreSQL `FOR KEY SHARE` foreign-key edges** that SQL-stream explicit-lock guards alone do not explain, plus multi-database development reset caveats. Every new FK or held-lock `INSERT`/`UPDATE` on these paths must update the driven lock-order tests and this map together.

## Provider configuration, OAuth, and MCP authorization lanes

- `Account` stays off the operational exclusive-lock ladder (`cost_unit` uses a nil-only guarded `UPDATE`, never `Account FOR UPDATE`), so child `INSERT`s referencing `account_id` (`FOR KEY SHARE`) cannot deadlock operational lanes.
- Any required issuing-`User` lock precedes the provider suffix. Zero DB locks or checked-out connections span outbound HTTPX/provider IO.
- **Provider OAuth & Config**:
  - Outbound claim: lock `ModelProviderConfig` → `ModelProviderOAuthSession`, insert `ModelProviderOAuthTask`, commit and release before IO.
  - Apply / stale collection: lock `Session` → `Task` (→ `ModelProviderCredential` on install; device-start install locks `Config` → `Session` → `Task` → `Credential` to enable the lane atomically). Delete `Task` children before `Session` (`RESTRICT` FK).
  - Disable / clear: lock `Config` → pending `Sessions` (→ `Credential` on clear).
  - `ProviderStart`: lock `ModelInvocation` arbiter only (reload `Attempt` under it without an `Attempt` lock; no budget or catalog lock). `ApplyResult` upserts `model_provider_runtime_states` last after Invocation and usage writes.
- **MCP OAuth**: follows the `Human User` → `McpConnection` lane. Internal OAuth token/claim updates preserve public `McpConnection#lock_version` so user edits/catalog refreshes do not spuriously conflict.

## Usage receipts, spend settlement, and content/schedule pins

- **Normal result & receipt write (`ApplyResult` + `UsageRecords::Record`)**: stage Active Storage blobs before opening the transaction; lock `ModelInvocation`, reload `Attempt`, write response/reasoning `ContentBody` rows, attach blobs, and insert immutable `UsageRecord` + increment `ModelUsageSummary` in the same transaction. Purge unattached staged blobs on any abort. `UsageRecord` carries only `account_id` as a live FK (all User/Workspace/Conversation/Invocation references are immutable UUID snapshots), preventing reverse FK edges into authority rows.
- **Time-bucket usage rollups**: claim `UsageRecord` receipts with `FOR UPDATE SKIP LOCKED` and update `ModelUsageRollup` buckets in sorted `[bucket_start_at, aggregation_key]` order; soft `User#cost_limit` checks read cumulative `ModelUsageSummary` rows without spend-settlement locks or budget ledgers.
- **Image generation convergence**: pin creating `User` `FOR KEY SHARE` *before* locking `Run` and `ModelInvocation` so publishing `ContentUpload` rows (which FK-reference creator `User`) never acquires `User` after `Run`.
- **Kernel schedule creation**: pin answering Agent `User` `FOR KEY SHARE` *before* `Conversation` and `Run` so `Schedule` User FKs cannot invert against a concurrent principal-before-Run path.
- **Memory Context writes vs. Conversation Fork**: Memory Context locks parent `User` / `Workspace` / `Conversation` rows with `FOR NO KEY UPDATE` (never `FOR UPDATE`), allowing concurrent `Fork` (which holds source `Conversation` while inserting child rows whose creator/answerer/turn FKs take `FOR KEY SHARE` on `User`s) without a lock cycle.
- **Task-scoped operations**: serialize on the owning `Run` lock; `TaskOperation` and observation `ContentBody` rows take no explicit lock. Reap deletes operation bodies before operations and parent tasks.
- **InferenceRequest shared `EventHost` & Drain**: `InferenceRequest` shares `events`, `event_items`, and `event_cursors` via `EventHost` (preserving `"osei"` replay cursors); both event convergence and `InferenceRequests::Drain` lock `InferenceRequest` before `ModelInvocation` (and only `event_cursors` takes an explicit lock on the event plane). Conversation reap locks `Conversation` then pending receipt-writing `ModelInvocation`s before deleting its `ModelUsageSummary`.
- **Proactive triggers, subscriptions & ordered outbox**: `ExternalTrigger`, `ThreadSubscription`, and `OutboxMessage` sit at the leaf of `FOUNDATION_LOCK_LADDER` after `Conversation` (`Outbox::ClaimDue` claims per-channel heads via `FOR UPDATE SKIP LOCKED` without holding parent Workspace/Conversation locks).

## Multi-database development reset caveats

- Between pre-release migration folds, prove migration round-trip against an empty primary by moving `db/schema.rb` aside and running `RAILS_ENV=development bin/rails db:drop:primary db:create:primary db:migrate:primary` (also guarded by `test/code_style/schema_round_trip_test.rb`).
- Rebuild the `queue` database only via database-qualified tasks (`RAILS_ENV=development bin/rails db:drop:queue db:create:queue db:schema:load:queue`). Avoid `db:reset:queue` (which runs primary seeds against the queue DB) and unqualified `db:migrate:reset` (which can overwrite `db/queue_schema.rb`).
