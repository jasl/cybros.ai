# Statuses

## Task statuses

`waiting | needs_approval | running | dispatched | awaiting_input | completed | failed | canceled | timed_out | uncertain | skipped`

A status names who is being waited on; the task's kind names what the wait is.

| Status | Who is waited on |
| --- | --- |
| `waiting` | A dependency |
| `needs_approval` | An approver — a model-composed tool call resting at the approval stage |
| `running` | The kernel: a round driving a provider call, or a kernel tool |
| `dispatched` | A holder outside the kernel with a bearer proof: a claimed tool call, or an await whose resolution token left in a receipt |
| `awaiting_input` | A person nobody handed anything to: a model's question through `ask` |
| `completed`, `failed`, `canceled`, `timed_out` | Terminal |
| `uncertain` | A claimed, non-replayable tool call whose executor expired with no result; a person's `retry` or `abandon` decides |
| `skipped` | A `propagate` failure upstream |

Each kind declares its own machine; a client that predates a status treats an unknown one as live.

## Failure policies

`on_failure` is `propagate` (skip not-yet-started descendants; joins treat the skip as settled non-success), `absorb` (settle in the failing write; dependents proceed) or `halt` (adjudication hold).

A `model_task` refused with `conversation_cost_limit_reached` uses effective
`halt` even if its declared policy is `absorb` or `propagate`. The declaration
remains unchanged, and explicit resolution or a settled race loser still takes
precedence. Raise or clear the [Conversation limit](agent-api/conversations.md#cost-limits),
then explicitly retry the held task to preserve completed work.

## Failure keys

`error: { key, detail? }` on a failed task. The keys and their recovery are listed in [Errors and recovery](../build/errors-and-recovery.md): `approval_denied`, `approval_expired`, `tool_failed`, `tool_timeout`, `tool_uncertain`, `tool_not_served`, `invalid_tool_arguments`, `truncated_tool_arguments`, `tool_input_too_large`, `invalid_tool_input`, `unknown_tool`, `result_unstorable`, `executor_revoked`, `await_failed`, `await_timeout`, `wait_target_not_found`, `delegation_canceled`, `delegation_abandoned`, `provider_http_error`, `provider_error`, `provider_overloaded`, `provider_transient_exhausted`, `attempt_budget_spent`, `provider_model_unavailable`, `provider_context_overflow`, `context_overflow`, `compaction_unavailable_under_raw`, `history_exceeds_fit`, `model_refused`, `model_capability_unavailable`, `missing_input`, `round_expansion_refused`, `input_source_unavailable`, `foreign_tool_history`, `hook_requires_model`, `run_canceled`, `join_loser_canceled`, `join_starved`, `quorum_unreachable`.

`conversation_cost_limit_reached` means the known Conversation cost reached its
limit before a priced model attempt was admitted. It creates no attempt or
usage receipt and does not trigger provider fallback.

## Run statuses

`pending | running | paused | needs_attention | canceling | completed | canceled`

There is no `failed`: a reasoned cancel is the run failing, and the turn derives its own failed state from a hold or that cancel. `needs_attention` carries `attention: { reason, blocked_task_keys }` with reason `halt_failure` or `deliverable_unresolved` (no clock); a `running` run waiting on a person carries `attention` with reason `awaiting_human` or `approval_required` on its park clock.

## Turn and variant

A turn's candidate (`active_variant`) and a separately running regeneration (`running_variant`). A variant reports its source (`manual`, `edit`, `inference`, `run`, `import`, `fork`, `fallback` with `origin_variant_public_id`) and its terminal outcome. After retention, `details_pruned_at` marks expired evidence.

## Inputs

Pending, `blocked` (with `blocked_reason`), consumed into a turn (read `…/materialization`), or deleted. Delivery modes: `queue`, `steer`, `steer_now`.

## Workspaces

`active | archiving | archived | restoring`; a deleted workspace is a tombstone absent from every surface.

## Conversations

The working list, the archive (`conversation_ended` with `reason: archived`, restorable) and the tombstone (`reason: tombstoned`).

## Schedules

`active | paused | canceled | completed`; `completed` means a one-time clock was dispatched and its child may still be running. `last_error_code: execution_in_progress` records a skipped recurrence.

## Executors

`status: active | revoked`; `presence: online | offline | not_yet_seen` (display only); `credential_epoch` advances on re-pair.

## Envelope caps

64 steps per request, 32 members per fan and per follower's wait, 33 reads per model step, 1 MiB payload; 1 MiB canonical JSON for `tool_definitions`; 64 KiB for `compaction_policy` and `approval_rules`.
