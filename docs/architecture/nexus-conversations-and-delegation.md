# Nexus conversations, inputs, ACLs, and delegation

This internal contributor reference documents the domain invariants and execution mechanics for `Conversation`, `Input`, `Turn`, `Variant`, `Speaker`, conversation ACLs, delegation, and side conversations in `nexus/`. Public wire contracts live under [`guides/reference/agent-api/`](../../guides/reference/agent-api.md).

## Configuration capture and named Agents

- `Conversation` is the person's unit; `Run` is the engine inside a run-backed turn (or standalone for workflows/background work); `InferenceRequest` seals one bounded direct model request.
- An execution captures its `agent_configuration` either from an inline input override or from the answering Agent's standing `User` declaration at turn materialization. Prompt/template, effective tools, approval rules, compaction, image model, hooks, memory limits, `conversation_reach`, model-selection intent, and ordered `fallback_models` freeze onto the `Variant`/`Run`/task owners. Later edits to the Agent's standing configuration never rewrite accepted or retried work.
- Declaration-spawned child Conversations and created Schedules likewise freeze their selected declaration, model-selection intent, and fallback candidates on creation.
- `PUT /agent_api/v1/profile/configuration` atomically replaces the Agent's configuration and owned `system_prompt` / `summarizer` documents under the `User` lock. Human Platform and Console views expose that declaration read-only; Presets and configuration editors belong to applications, not Nexus.
- A paired instance may declare named Agents via `PUT /agent_api/v1/profile/agents/{name}`, forming `<identifier>/<name>` under the same steward (`named_agent_scope ∈ {instance, steward}`). A named Agent has no own credential or executor address, cannot declare further named Agents, and uses its declarer's application transport while both remain active under the same steward. Removing or reassigning the named Agent fences that shared serving without revoking the declarer's credentials.

## Inputs, steering, speakers, and group chat

- Conversation `inputs` are the single durable, ordered, idempotent waiting room:
  - `queue` drains at a turn boundary; future `deliver_at` rows (clamped between 2 minutes in the past and 10 years ahead; unavailable on steers, standalone runs, and kernel mail) remain outside the active queue until due and recheck write standing on drain.
  - `steer` drains in arrival order at the next unambiguous model boundary of the in-flight Run, appending trailing messages before sealing (never mutating an already-sent request). An unconsumed ordinary steer queues on settlement (`steer_target_settled`), whereas an explicit `expected_steering_run_public_id` refuses an idle/changed target and cancels on settlement.
  - `steer_now` may insert an earlier model boundary ahead of tool-blocked mainline continuation while preserving every pending tool claim, deadline, and final join. A held `steer` can promote to `steer_now` in place.
  - A queued `direct_reply` with authored `steps` seeds its model task and appends trailing steps atomically on first materialization; regeneration and later inputs never replay those authored steps.
- `origin ∈ {person, agent, task_result, child}` is closed attribution; only `Input::KERNEL_ORIGINS` (`task_result`, `child`) confers kernel-mail precedence (always queued, drained ahead of principal inputs, immutable to users). Kernel mail is authored as the requesting Run's creator with a separate child/task stamp — never impersonating the child's answerer.
- Speaker attribution renders once through `Conversations::ContextAssembly::SpeakerEnvelope` (`member | persona | ingress | system`). Host voices render bare only for the creator, answerer, or answerer's steward without a sender stamp; other principal voices wrap in `<message ...>` with reversible `<` escaping on `<message `, `</message`, `<task_result `, and `</task_result`. Agent-controlled ingress speakers register via `POST /agent_api/v1/profile/ingress_speakers` and render as `kind="ingress"`.
- Group chat resolves each input's explicit answerer (`@handle` or UUID) or the conversation default, freezes the answerer on the reply `Turn`, and resolves relative `Speaker` memory per input/execution rather than pinning the group to its first sender. For another Agent's historical turn, assembly renders one wrapped user-side segment of final text rather than replaying that peer's internal tool rounds.

History import creates a root Conversation with the ordinary creation policy and idempotent receipt. In that transaction, terminal turns receive fresh identifiers, sealed prompt/content bodies, and one active variant with source `import`. The importing member owns the entries. Executions, prior identities, ACLs and usage records are outside the transcript.

## Access control and Workspace messaging policy

- Under Workspace access (`account_wide | private`), every Conversation carries `access_default ∈ {full, read, none}` (born `full`) plus named per-principal entries (`PUT …/access` whole replacement by a `full` principal with Workspace write standing). Creator and answerer hold `full` by derivation (no Workspace-owner or system-user bypass).
- `Conversation.readable_by` enforces concealment (`none` answers `404` on every member-plane surface, never `403`); `writable_by?` gates mutations (`read` refuses `not_authorized`). Kernel-internal writes and completion mail do not consult member-plane ACLs.
- Workspace messaging policy belongs to each recipient Agent (`public` by default; `private` restricts new direct `send`, `request`, and `spawn` from other Agents to its allowed list plus self). Only the active Human Workspace owner updates it under `Workspace#lock_version`.
- `ConversationLink` is a separate bilateral message grant between two exact `(Conversation, Agent)` pairs (ordinary messages only — no history read, `request`, or `cancel`). Closing or losing endpoint/steward/Workspace authority permanently closes the link in the authority transaction.

## Delegation, takeover, and Side conversations

- `spawn` creates a child Conversation (`parent_conversation_id`, `spawn_node_id`, unique `spawn_label` per parent), copying ACLs and billing and inheriting the calling execution's frozen default Runner unless overridden. Every `spawn` and `request` attaches a kernel-only `delegation_task` bound to the child's position-zero Turn execution; `turns.relayed_at` plus recurring convergence guarantee level-triggered result delivery. Never lock a child Conversation while holding its parent Run lock (lock target Conversation first, then Run IDs in ascending order).
- `conversation_reach ∈ {workspace, subtree}` is frozen per execution (and persisted onto spawned children, forks, and schedules so `subtree` cannot widen after parent reaping).
- Human `takeover` (`POST …/takeover`, Human member credential + `full` standing) detaches a spawned subtree in place (`taken_over_at`, `taken_over_by_public_id`), releases crossing queued/historical requests (`source_released_at`), settles pending completions as `completed` with `outcome: taken_over`, and closes crossing `ConversationLink`s. Lock order: lifecycle root and target Conversations first, then live request-owner closure in ID order with `FOR NO KEY UPDATE NOWAIT` (`conversation_busy` on contention).
- Side conversations share settled parent history plus one frozen reference Turn snapshot of an in-flight/held parent turn, followed by a user-role boundary so provider system-hoisting preserves the cached prefix. Sides never write to the parent, are hidden from ordinary lists, cannot nest/archive/spawn, and reap immediately on delete or parent archive/tombstone.

## Turn settlement, Stop ownership, and retention

- `active_variant` and optional `running_variant` are distinct timeline projections. `needs_attention` or reasoned cancellation fails the Turn and opens the gate; `awaiting_human` and `approval_required` keep the Turn running on park clocks.
- Conversation `Stop` and variant replacement (`regeneration` or changed `activation`) set write-once `Run.stopped_at`, cutting unfinished work, undelivered callbacks, supplementary replies, and exact derived child requests (without canceling later independent requests in a reused child Conversation or natural background work on new user input).
- Compatible arrived independent worker finals may be consumed into one combined reply after fencing each source; `callback_sources` retains per-receipt pointers, and stopping one source afterward does not retract the combined reply.
- Conversation archive closes new independent inputs immediately while allowing already accepted work, approvals, and child completion mail to finish. Execution detail retention defaults to 90 days (`details_pruned_at`), preserving prompts, delivered follow-ups, `retained_model`, and final answers afterward.
