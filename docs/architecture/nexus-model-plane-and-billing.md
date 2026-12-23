# Nexus model plane, provider authorization, fallback, and metering

This internal contributor reference covers catalog compilation, `ModelProviderConfig`, Codex subscription OAuth, bounded model fallback, and usage metering in `nexus/`. Public contracts live under [`guides/reference/platform-api/`](../../guides/reference/platform-api.md) and [`guides/reference/agent-api/models.md`](../../guides/reference/agent-api/models.md).

## Catalog compilation and `ModelProviderConfig`

- Nexus ships no model selector; selection/routing is deployment/application policy (`unknown_model_selector` refuses before IO). Reasoning enablement and `effort` are independent semantic options compiled per model's declared capabilities and `wire_options.prompt_format`.
- Base catalog fragments (`config/model_catalog/*.yml` + flat `config.d` overlays, price-free `model_definitions` inheritance) compile atomically at boot.
- `ModelProviderConfig` is the sole database overlay per `(account_id, provider_id)` (`lock_version` optimistic CAS, 256 refs / 2 MiB canonical JSON bound):
  - `provider_definition`: optional complete provider replacement.
  - `model_overrides`: `upsert` or `remove` entries, `retained_catalog` (refreshed on enablement, authoring, and installation prep — never on reads or inference), manual `hidden_models`, and `unavailable_models` (set by complete `model_discovery`, structured `model_test` missing/retired errors, or explicit operator mark; cleared on successful test or listed discovery).
  - Invalid stored entries warn and are ignored without poisoning valid siblings or the file base; database unavailability fails closed rather than acting as an empty overlay.
  - `Retry-After` responses write a per-Account/provider admission floor (`model_provider_runtime_states`), read by candidate selection and projected as `unavailable_until`.

## Provider subscription OAuth (Codex)

- Provider OAuth (`ModelProviderOAuthSession` + private `ModelProviderOAuthTask` rows, pinned issuer/endpoints, zero user-supplied URIs) is an Account-admin workflow separate from first-party `/oauth` and MCP OAuth; it never mints a Nexus principal.
- Fail-closed single-use grants: each outbound wire exchange runs under a persisted `ModelProviderOAuthTask` claim with redirects and automatic retries disabled, releasing all DB locks/connections before HTTPX IO. Ambiguous/lost responses terminalize the Session, clear encrypted secrets, and require a fresh device start — never retrying a spent refresh token.
- Successful device start or API-key save enables the `ModelProviderConfig` lane atomically; `disable` and `clear` lock `Config` → pending `Sessions` → `Credential` to revoke in-flight ceremonies so late callbacks cannot re-enable the lane.
- Usability requires `expires_at > now + profile.total_execution_deadline + 5.minutes` (`oauth_clock_skew`); bounded proactive single-winner refresh runs before admission/start. Local `CODEX_AUTH_FILE` seeding (`InstallOAuthPair`) lives strictly in `e2e/products/manual` for development/test only.

## Execution dispatch and bounded model fallback

- `ModelInvocation` seals the assembled request and semantic options at acceptance (`priority = 1` for interactive human turns vs `0` for schedules/delegations/non-human triggers). `ModelInvocations::Wake` nudges `bin/model_runner` (`Async`/`async-http`) via `pg_notify` (enqueuing `RunJob` only in `test`), and `ModelInvocation#terminalize` sends an immediate `"cut"` notify for `<1ms` stream cancellation; `ProviderStart` arbitrates under the `ModelInvocation` lock so exactly one host executes each `Attempt`.
- `ConvergePostCut`, `DeadlineSweep`, and `RedriveStalled` reconcile canceled, expired, and stalled prepared attempts from bounded keyset windows without repeating started provider IO.
- Bounded model fallback traverses the execution's captured ordered `fallback_models` and selection constraints:
  - Disabled providers, missing credentials, and hidden/unavailable models are **skipped before IO** without consuming retry/failure budgets or resetting deadlines.
  - Model-constrained requests switch providers only when the Catalog explicitly declares exact model/version equivalence and provider changes are permitted; `provider/model` pins require explicit permission to change either axis; no-fallback constraints win unconditionally.
  - After bounded per-route retries exhaust on timeouts, stream/connection drops, or retryable 5xx errors (never content/classifier refusals or auth/4xx errors), recovery advances to the next compatible candidate at most once per route, withdrawing partial output, re-compiling the canonical source for the new target, and narrating `model_change` without replaying completed tools.

## Metering and cost limits

- Usage is an append-only `UsageRecord` ledger in optional configure-once `Account.cost_unit` (`numeric(38,18)`), carrying plain string `billing_tag` labels (`Nexus::BillingTag`) without a separate `billing_subjects` table. Unknown money stays `nil` (never coerced to zero); complete all-zero schedules record exact `0`.
- Each Human payer has `USER_BACKGROUND_LIMIT = 15` concurrent background slots plus `+1` reserved interactive human priority slot (`USER_ACTIVE_LIMIT = 16`) covering their stewarded Agents. Optional soft `User#cost_limit` (`decimal(38,18)`) checks cumulative `ModelUsageSummary` spend without spend-settlement batches or budget ledgers (costing zero SQL queries when unset).
- Conversation `cost_limit` is a soft runtime guard over known cumulative Conversation cost; hitting the limit halts the `model_task` (`conversation_cost_limit_reached`) for explicit retry after raising or clearing the limit.
