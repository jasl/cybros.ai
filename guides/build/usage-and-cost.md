# Usage and cost

Every model invocation records its usage: tokens by kind, the model and provider that answered, and the cost when the model has a price in the account's unit. Usage is a kernel fact independent of settlement; nothing an application does rewrites a recorded invocation.

## Where to read it

| Scope | Where |
| --- | --- |
| One run | `usage` events on the run's feed; the run and task reads |
| One conversation | `usage_summary` on the conversation: cumulative tokens and known cost across every candidate and background call. Choosing another candidate or undoing a turn never subtracts spending. |
| One direct model call | The InferenceRequest's result |
| Readable work | **Overview** shows period usage attributed to currently readable Conversations; [Work report](../reference/agent-api/work-report.md) and [Work analysis](../reference/agent-api/work-analysis.md) (`GET /agent_api/v1/work_analysis`) provide programmatic breakdowns and p50/p95 latency |
| The account | **Administration → Usage** and the Platform API's [admin usage report and analysis](../reference/platform-api/admin-model-usage.md) (`GET /api/v1/admin/model_usage/analysis`) provide aggregate usage and latency percentiles without member activity or content drilldowns |

Usage survives [retention](../operate/retention-usage-budgets.md): after execution detail is pruned, the conversation's summary keeps its totals.

## Cost

Cost is an estimate from the model's optional pricing (amounts per million tokens) in the account's configure-once cost unit. Work with missing or unresolved pricing runs unmetered: quantities are recorded and the monetary amount stays absent. A complete explicit zero-price schedule produces a zero estimate. Token counts come from the model's declared tokenizer where one is preloaded and are planning inputs, not an exact prediction of provider billing.

## Limit one Conversation's cost

Set `cost_limit` on the Conversation when a long-running task should stop
admitting priced model work at a chosen known subtotal. The limit uses the
Account's cost unit and the existing cumulative usage. It does not include child
Conversations, and forks, Sides and spawned children start uncapped.

When the subtotal reaches the limit, a refused model task reports
`conversation_cost_limit_reached` and holds its Run for repair. Read the current
Conversation, PATCH a higher `cost_limit` or null with its `lock_version`, then
retry the failed task. This preserves completed tools, results and the original
execution. Raising the limit alone does not restart work; a direct reply uses
Regenerate after adjustment.
The browser provides the same explicit sequence; see
[Recover a Conversation cost limit](../operate/recover-conversation-cost.md).

Already admitted calls can finish, so actual cost may overshoot. Known-free and
unmetered work retain their ordinary admission rules; unknown costs stay absent.
Display `cost_complete: false`
as an incomplete known subtotal. See [Conversation cost limits](../reference/agent-api/conversations.md#cost-limits)
for exact amounts, permissions and admission behavior, and
[Errors and recovery](errors-and-recovery.md) for task repair.

## Prompt caching

The continuation chain is designed around cache reuse: the declared tool list sits at the front of every cached prefix (which is why the declaration is replaced whole, not merged), and continuations replay the same history so providers that support prompt caching reuse it. Cache markers are placed after prompt-format adaptation, during request compilation.
