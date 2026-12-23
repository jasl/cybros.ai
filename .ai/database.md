# Database Principles

**Applies to:** `nexus/` — the only project with a database. Subsystem lock/FK maps and multi-DB reset caveats live in `docs/architecture/nexus-lock-edges.md`.

## Schema & Migration Policy

- `nexus/db/schema.rb` is the canonical schema (`db:schema:load:primary`; guarded by `test/code_style/schema_round_trip_test.rb`).
- **Pre-release folds**: at a fold `db/migrate` collapses to `create_nexus_schema`; between folds, author one migration per concrete schema change (named for the domain purpose, never a plan/phase). Pre-fold dev DBs reset with `bin/rails db:reset` before `bin/setup`. Stable public releases will retain normal incremental migrations without resetting user data.
- Reversible `change` or documented `up`/`down`; separate DDL from large DML; never reference `app/models` or services inside migrations.
- **Ownership & `account_id`**: create children through `owner.children.create!`/`build`. Denormalize `account_id` (`belongs_to :account, default: -> { parent.account }`, `attr_readonly`) on domain tables except pure join rows (`content_body_uploads`) and immutable children of account-anchored parents (`usage_budget_entries`). Self-referential `users` FKs (`steward_id`, `derived_from_id`) use `on_delete: :nullify` + index; removal is a model status transition, never `dependent: :destroy`.
- **Constraints vs. validations**: Active Record owns business/vocabulary/bound validations (new status columns omit length limits); **do not use `add_check_constraint`** without explicit user approval. Use DB types, `NOT NULL`, FKs, and unique indexes for structural/concurrency winners. *(Named exception: model execution, usage/billing, and content storage rely on single semantic writers and row serialization rather than `(account_id, id)` composite FKs or partial active-attempt unique indexes.)*
- **JSONB & soft lifecycle**: use `StoreModel` for stable JSONB shapes, plain `jsonb` (never `jsonb[]`) for open payloads, Active Storage for blobs, and full-row loads until profiling proves otherwise. Express archive/delete with `archived_at`/`deleted_at`/`tombstoned_at` and explicit scopes — never `default_scope`.

## Query Design & Hard-Window Discovery

- Prevent N+1 on every collection; use Pagy (`api.md`) or keyset cursors with deterministic tie-breaker ordering; prefer `WHERE EXISTS` over unbounded `pluck` + `IN`.
- **Hard source-window rule for recurring/bulk sweeps**: a trailing `LIMIT` does not bound work if joins, `OR`s, or sorts run first. Materialize an index-aligned source window first (counting every scanned row against batch budget) and apply cross-table predicates only to that window. Verify skewed hot paths with `EXPLAIN (ANALYZE, BUFFERS)` so `LIMIT` stops an order-preserving `Index Scan` / `Index Only Scan` (no pre-limit sort/bitmap/PG18 skip scan; drop rival ambiguous indexes).
- Synchronous chartered authority cuts (one indexed set `UPDATE`/`DELETE` on owning rows) are already bounded by that single statement — do not wrap them in temp tables or cursors, but verify index entry and bypassed callbacks/projections.

## Locking Ladder & Transactions

Use the weakest mechanism that proves the invariant:

1. **DB unique/FK constraints** (`create_or_find_by!`; rescue `RecordNotUnique` only when a friendly loser is contracted).
2. **Lock-free preconditions & guarded `UPDATE ... WHERE`** (`0` rows = lost race).
3. **Optimistic `lock_version`** (handle `StaleObjectError` inside the service, never controller `rescue_from`).
4. **Single-row `with_lock` on the mutated aggregate** (`Model.lock.find_by` for ID-addressed jobs). Any second lock, relation lock, or sweep lock requires a site comment naming the race. Never walk recursive ancestor locks (`Conversation` takeover's sorted `FOR NO KEY UPDATE NOWAIT` closure is the sole chartered exception).
5. **`with_advisory_lock` last**, bounded timeout, pinned in `test/code_style/advisory_lock_sites_test.rb`.

- **Global lock order**: enforced mechanically by `test/test_helpers/lock_order_test_helper.rb` and `test/lock_order/*_test.rb`. Extend the guard and add race tests whenever adding a locked table or multi-row lock path.
- **Snapshot & implicit FK locks**: a blocked `UPDATE` sees only its statement-start snapshot — run claim and same-transaction collateral in separate statements under the held lock. Remember every `INSERT` or FK update acquires `FOR KEY SHARE` on referenced parent rows (`docs/architecture/nexus-lock-edges.md`) — never point a held-lock FK back above an already-locked table.
- **Short transactions & KDF**: zero HTTP, filesystem, KDF/BCrypt, or long CPU inside transactions or locks; render/list/status reads take zero locks; prepare password digests before locking and recheck winner-owning fences on commit.
