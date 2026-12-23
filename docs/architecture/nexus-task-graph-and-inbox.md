# Nexus task graph, approvals, executors, and task inbox

This internal contributor reference documents the execution graph, tool/executor routing, approval evaluation, and distributed task inbox in `nexus/`. Public contracts live in [`guides/reference/agent-api/`](../../guides/reference/agent-api.md) (`runs.md`, `run-steps.md`, `executor-inbox.md`, `executor-operations.md`).

## Task graph, failure policies, and lifetimes

- Clients author steps in written order — never raw edges. `parallel` names a fan; `until: any | k` and `losers` name its barrier. Non-mainline model steps read only their own prompt plus explicitly named `results` in order; only the Run's mainline reads mainline history alongside named results.
- Rounds advance strictly from returned tool calls, never provider stop reasons; every call receives a paired result (including synthetic error envelopes when unserved or truncated). Output-limit cuts (`finish_quality`) still execute valid parsed calls; classifier blocks fail `model_refused` with partial output discarded and zero same-model retries.
- Repeat brake: a round whose read elements all appeared in the preceding 16 non-poll rounds (`read_process` excluded unless new material arrived) is stale; 8 stale rounds followed by repeated calls fail `round_expansion_refused / repeat_call_loop`.
- Failure policies: `absorb | propagate | halt` (model tasks default to `halt`; client-authored tools to `propagate`; model-authored `delegate_task`/`ask` and tool fans to `absorb`, except `conversation_cost_limit_reached` which forces effective `halt` until human retry after raising/clearing the limit).
- `lifetime ∈ {turn, conversation}` and `wake ∈ {auto, passive}` are independent axes from waiting (`detached`). Turn-owned work must settle before the Turn reply becomes final; conversation-lifetime background work delivers supplementary turns via kernel mail after the original reply settles.
- `pause / resume / stop` operate on a virtual clock: park deadlines freeze while paused and shift only on `resume`. Optional `turn_start`, `pre_compact`, `post_compact`, and graceful `stop` hooks run as ordinary tasks without a second scheduler.

## Task-scoped operations (code orchestration)

- Externally claimed `ToolTask`s may submit child tool, model, ask, step-batch, and observation requests under their active claim (`guides/reference/agent-api/executor-operations.md`). The kernel remains language- and runtime-neutral: JavaScript (`rho-codemode`) is an Agent-side binding, never a kernel VM.
- Child operations inherit or narrow the frozen execution declaration, model authorization, and executor routes. First observation seals an immutable `ContentBody` on the operation row. Final publication is write-once and requires observing accepted children or explicitly releasing them to background; parent failure cancels attached unfinished children.

## Asks and approval stage

- `ask` is an addressed human wait (24-hour per-park deadline; `indefinite: true` only for explicit member-authored coordination without human attention). Resolution records `resolved_by` (`kind`, `public_id`, `handle`).
- Every tool task crosses the approval stage between ready and running under frozen `approval_mode ∈ {bypass, ask, rules}` and ordered rules (`deny` > `ask` > `allow` over tool glob + dotted input path + anchored value glob). Inputs may tighten `bypass → ask → rules`, never loosen.
- `needs_approval` lists as a notice on the Agent's inbox (`kind: approval`) and settles only on the member plane (`approve` / `deny` by a principal with Run write standing) or 24-hour expiry (`timed_out / approval_expired` rechecked under the Run lock).

## Five tool sources, executor roles, and deferred schemas

- Every callable resolves to one authority across five provenance sources: **Nexus kernel**, **Runner**, **Tool provider**, **Agent**, and **MCP connection**. Agents may alias kernel tools and map parameters while canonical routing and reserved namespaces stay intact.
- Executor registrations (`agent`, `runner`, `tool_provider`) poll Nexus over outbound HTTP; Action Cable and `Nexus::Presence` are latency/display hints only. An `agent` address may also announce `services.runner` (`application_owner` serving its Agent and eligible same-steward named Agents). Independent `runner` and `tool_provider` registrations belong to one Human `manager` with creation-frozen `assignment_scope ∈ {user_private, account_wide}`.
- Runner targets freeze at task acceptance (`InputHost#set_default_runner` affects future acceptance only). `RunnerEffects` records each Runner's earliest claimed write (`untouched | touched | unavailable`) and optional checkpoint for independent per-Runner restore. Tool providers use Workspace role pools (`tool_provider_overrides`, namespace-grained).
- Human-owned `McpConnection` rows store encrypted write-only credentials/OAuth state; active stewarded Agents import exact `{connection_public_id, tool_name, name}` entries from the saved catalog at declaration freeze, and Nexus performs bounded HTTP `tools/call` after rechecking live owner/steward/connection authority.
- When `defer_loading: true` is paired with eager `nexus.tools.search` and `nexus.tools.call`, wire projection omits deferred tool schemas until queried against the frozen execution catalog.
- Captures upload via `POST /agent_api/v1/executor/uploads` and bind through committed `resource_link`s; task-attached WebRTC signaling exchanges bounded offer/answer slots without routing media through Rails.

## Task inbox, deadlines, and recovery sweeps

- One level-triggered inbox serves all executor roles: exclusive `claim` rotates `Claim-Token` with a single renewable task deadline (`task_deadline_extended`), and `commit` writes once.
- Claimants recover missed cancellations via lock-free `GET` on the exact claim with `Claim-Token` (`not_claimant` / inactive cancels local context; transient errors preserve execution).
- Expired claims follow the tool's declared effect profile: replayable tools become `timed_out`; non-replayable claimed tools become `uncertain` for human `retry` or `abandon` — never blind automatic replay.
- Managed deployment maintenance overlays one `Account` maintenance timestamp across active clocks, closing new admission/claims while in-flight HTTP commits finish, then repays the interval once on resume.
- `Runs::ScheduleSweep` and `Conversations::Inputs::WakeDueJob` provide bounded, keyset-paginated recovery floors over durable database state whenever after-commit wakes are dropped.
