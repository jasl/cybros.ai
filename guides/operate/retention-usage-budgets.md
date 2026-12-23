# Retention, usage and cost

## Execution detail retention

Nexus keeps conversation text and reclaims completed execution detail. The account's retention window defaults to 90 days after an execution completes.

What stays: turns and candidate answers, their original prompt, final content, model selection and landed follow-up messages; forks keep referencing them; keyword search keeps working. What is removed: the execution graph, task inputs and outputs, tool result bodies, sealed provider requests and responses, reasoning traces, invocation attempts and invocation-owned output files. A run keeps its public identity and terminal state; the conversation's cumulative usage keeps its tokens and known cost.

Change the window under **Administration → Retention**, or:

```sh
./cybros cmctl account retention        # read the current setting
./cybros cmctl account retention 180    # retain details for 180 days
./cybros cmctl account retention off    # disable automatic cleanup
```

The background jobs service must be running for cleanup. Increasing the window or disabling cleanup cannot restore removed detail; restore a backup if it is needed. The event feed keeps its separate 30-day replay window. Standalone runs and direct model requests have their own lifecycle.

After expiry, a run's detail routes return `410 execution_details_pruned`, regeneration of an expired answer returns `409`, and new inputs still work with the retained history. See [Errors and recovery](../build/errors-and-recovery.md).

## Usage

Every model invocation records its usage. A conversation's `usage_summary` accumulates tokens and known cost across every candidate and background call; choosing another candidate or undoing a turn never subtracts spending. The [work Overview](work-console.md) shows period usage attributed to currently readable Conversations. Administrators read account-wide aggregate usage under **Administration → Usage**, with provider, model, workload and attempt-status filters. It provides no member activity or content drilldowns.

Cost is an estimate from the model's optional pricing in the account's cost unit. Work with missing pricing runs unmetered: quantities are recorded, monetary amounts stay absent.

## Cost unit and Conversation cost limits

The account's cost unit is configured once — USD by default at owner creation, or another unit chosen under **Advanced options** on that form — and never changed afterward. Model pricing in a different unit leaves cost unknown rather than converting it; model calls run regardless.

Members can set a [Conversation cost limit](../build/usage-and-cost.md#limit-one-conversations-cost)
for work they control. It uses that Conversation's own known subtotal and grants
no administrator access to its content or execution controls; see
[Recover work after a Conversation cost limit](recover-conversation-cost.md).
The API is described in [Account retention](../reference/platform-api/retention.md),
[Admin models](../reference/platform-api/admin-models.md) and
[Admin model usage](../reference/platform-api/admin-model-usage.md).
