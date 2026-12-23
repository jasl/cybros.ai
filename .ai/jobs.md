# Job And Queue Principles

**Applies to:** `nexus/` — Active Job, Solid Queue, `bin/model_runner`, and asynchronous recovery. Subsystem sweep details live in `docs/architecture/{nexus-task-graph-and-inbox,nexus-model-plane-and-billing}.md`.

## Execution Hosts & Dispatch

- All model inference workloads (`text_generation`, `embeddings`, `image_generation`, `speech_generation`, `transcription`, `decision`) run on `nexus/bin/model_runner` (Async fiber reactor + `async-http`), listening on PostgreSQL `NOTIFY` (`model_invocations` wake + `"cut"` mid-stream abort) with a `30s` fallback tick. Action Cable cross-process fan-out rides `ActionCable::SubscriptionAdapter::PgNotify` (`LISTEN/NOTIFY` with automatic Base64 chunking over `6,500` bytes — zero `cable` or `cache` PostgreSQL databases). Zero DB connections or locks are held across provider IO.
- `ModelInvocations::Wake` notifies `model_runner` immediately via `pg_notify` (enqueuing `RunJob` only in `test` where `model_runner` is absent); `ExecuteAttempt` + `ProviderStart` arbitrate under the `ModelInvocation` lock so exactly one claimant runs IO while others no-op.

## Shallow Job Boundaries

- **Thin shells**: `perform` deserializes JSON-native IDs/small option hashes (highest-level resource first, trailing options last; never Active Record instances, secrets, or large prompts), calls one domain service or model class method, and optionally re-enqueues from its result (`nexus/Archspec.rb`). Recurring schedules live in `nexus/config/recurring.yml`.
- **Explicit context & mailers**: jobs never read `Current` (test helpers null `Current` around `perform_enqueued_jobs`). Action Mailer (`ActionMailer::MailDeliveryJob` with GlobalID/ID args) is the sole framework exception; ordinary email is best-effort without custom retry ledgers.
- **Naming & operability**: pair `_later`/`_now` only when both sync and async entrypoints have callers. Look up records with `find_by` (no-op if gone), recheck ancestor archive/removal/takeover (`source_released_at`) at perform and checkpoints, document idempotency, and enqueue after commit.

## Continuation, Sweeps, And Failure Handling

- **Bounded keyset hops**: work spanning IO or large sets advances via short transactions and cursor-carrying job hops (`ActiveJob.perform_all_later` over `in_batches`; `ActiveJob::Continuable` only for worker-stop resumption). Obey `database.md`'s hard source-window rule: every scanned source row counts against batch budget. *(Framework exception: `SolidQueue::Job.clear_finished_in_batches` hourly self-draining cleanup in `recurring.yml`.)*
- **Level-triggered recovery**: Solid Queue uses its separate `queue` DB without an outbox; durable rows in `primary` are truth, and two consolidated recurring sweeps in `nexus/config/recurring.yml` — per-minute `Sweeps::RecoveryJob` (`ScheduleSweep`, `WakeDueJob`, `relay_spawned_replies`, `RedriveStalled`, `ConvergePostCut`, `DeadlineSweep`, OAuth/task convergence) and hourly `Sweeps::HygieneJob` (`Sweeps::Maintenance` reapers/rollups/retention) — recover any lost after-commit wake without per-minute idle queue storms. Provider OAuth continuation jobs carry only the `ModelProviderOAuthSession` UUID and recover strictly from durable task deadlines, never Active Job retries.
- **Failures & logging**: let unexpected exceptions propagate; external side effects needing retry declare finite `retry_on` backoff, finite HTTP timeouts, and idempotency keys where supported. Log concise `event=` progress lines (`backend-rails.md`).
