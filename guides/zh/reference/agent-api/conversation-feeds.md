---
title: "会话事件与实时流"
description: "会话的持久化事件重放与瞬态文本流、进度流：载荷结构、订阅过滤与断线恢复规则。"
---

# 会话事件与实时流

一个会话在同一宿主上发布三条数据流。**事件流（event feed）**是持久化的：事件条目与它所记述的业务行在同一事务中提交，既可通过 HTTP 游标重放，也会在 Action Cable 上实时镜像推送。**文本流（transcript feed）**承载轮次在生成过程中的增量输出，以及结束时的定稿正文。**进度流（progress feed）**承载执行过程中正在发生的瞬态进展。只有第一条流支持历史重放；后两条流均为实时尾部流（tail）。

它们共享统一的宿主平面：独立 Run 也在其自有地址上发布完全相同的三条流（见 [Runs](runs.md)），因此每条持久化事件都会通过 `resource: {type: "conversation" | "run", public_id}` 标明所属宿主，且两类宿主共用同一套封闭事件字典（并非每种事件类型都会在两类宿主上同时出现）。

## 路由 {#routes}

```http
GET /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/events
WS  /agent_api/v1/cable
```

## 重放事件流 {#replay-the-event-feed}

### 端点 {#endpoint}

```http
GET /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/events?after={cursor}&limit={n}
```

### 请求 {#request}

| 参数 | 含义 |
| --- | --- |
| `after` | 上一页返回的不透明 `cvei` 前缀游标。省略时从当前保留窗口的最早事件开始读取。 |
| `limit` | `1`–`200`；默认 `100`。 |

### 响应 {#response}

返回 `200`，包含事件列表及分页元数据。序列号（`sequence`）在单个宿主内局部单调递增，契约结构与 InferenceRequest 事件重放一致。

```json
{ "events": [ { "public_id": "…", "sequence": 41, "cursor": "cvei_…", "type": "turn_status", "resource": { "type": "conversation", "public_id": "…" }, "occurred_at": "2026-09-08T00:00:00Z", "payload": { "…": "…" } } ],
  "pagination": { "next_after": "cvei_…", "watermark": 41 } }
```

`pagination.next_after` 指向本页最后一条事件；空页时为 `null`。

`pagination.watermark` 是已提交的最大序列水位线，供持久化消费端冻结以界定追赶重放的终点。即使旧事件过期被清理，水位线依然保留：若返回空页但 `watermark` 大于消费端已消费的序列号，说明中间已有提交过的进度过期不可重放。此时应直接从宿主的当前持久化资源状态刷新本地投影——切勿凭空伪造事件，也切勿用 `watermark` 拼接推算不透明游标。

## 订阅实时流 {#subscribe}

在 `/agent_api/v1/cable` 上订阅 `AgentAPI::V1::ConversationEventsChannel`，传入参数 `workspace_id`、`conversation_id` 与 `items`。同一个频道承载四种订阅模式：

| `items` | 外层封装 | 推送内容 |
| --- | --- | --- |
| `events`（默认） | `{event}` | 所有对外投影的持久化事件 |
| `lifecycle` | `{event}` | `turn_status`、`attention_required`、`conversation_ended`、`conversation_taken_over` |
| `transcript` | `{type, …}` | 增量片段与已定稿快照（见下文） |
| `progress` | `{frame}` | 瞬态进度帧（见下文） |

运维控制台通常订阅 `lifecycle`，调试工具订阅 `events`，聊天界面订阅 `transcript`：每个客户端只接收自己真正消费的数据，无需解码再丢弃。

订阅建立时执行与 REST 完全相同的可见性检查，`none` 权限与资源不存在一样直接拒绝。修改会话的访问权限列表不会主动断开已建立订阅的 WebSocket 连接，但后续 REST 读取会立即按新权限生效；若客户端需要在权限收窄时立即终止实时订阅，应主动关闭该订阅。工作区级权限撤回则不同：内核会请求断开相关成员的 WebSocket 连接，促使其重连并在当前权限下重新校验订阅。该断连通知属于尽力而为（best effort）——持久化重放与 REST 接口始终独立强制执行实时权限校验。

## 事件载荷 {#event-payloads}

完整的 27 种封闭事件类型字典列于[事件字典](../events.md)。以下是会话宿主上各类事件携带的具体载荷：

**`input_accepted`** 在每一行上都携带 `origin`、`authored_by: {kind, handle, display_name}` 与接收方 `answering_user_public_id`；在带有来源印记的行上携带 `sender_conversation_public_id`；在定时投递行上携带 ISO 8601 格式的 `deliver_at`；在内核回执邮件（kernel mail）、Agent 的 `send` 消息以及在 Run 内部直接消费的回执（此类回执不带 `input_public_id`）上携带 `run_public_id` 与 `task_key`。

绑定特定目标的介入指令（pinned steer）还会额外携带 `expected_steering_run_public_id`，标识受理输入时锁定的精确目标运行实例。请注意区分它与 `run_public_id`（后者在存在时标识发送方自身的运行实例）。输入被受理本身并不证明该输入已被消费或已成功生成回复。

**`input_edited`** 在输入 PATCH 设置了定时投递时间时携带保存后的 ISO 8601 `deliver_at`（包括保留原有定时计划的纯文本修改，以及传 `deliver_in: "0s"` 使其立即到期的修改）；未设时间的输入省略该字段。由内核触发的状态转换可能携带 `reason`：`follow_up_bound` 表示排队消息已被绑定为内核植入轮次即将消费的队首；`steer_target_settled` 表示目标运行结束时仍未落地的介入指令被释放回普通排队状态。

**`input_deleted`** 携带 `input_public_id`、`queue_position` 与 `steer_canceled`。锁定目标的介入指令还会携带其 `expected_steering_run_public_id`。`steer_canceled` 为 `true` 记录某条介入指令已取消，但并不区分是谁取消的或因何取消；目标执行自然结束同样会移除尚未消费的锁定介入指令。

**`input_materialized`** 携带 `input_public_id`、`queue_position`，且当它开启一个会话轮次时，在同一事件中一并携带 `turn_public_id`、`variant_public_id` 以及可空的 `run_public_id`。被消费进某个模型轮次的介入指令会指明该执行实例并额外携带 `task_key`；独立 Run 则没有会话轮次或候选回答字段。请保存这些身份标识，以便在后续发生手工重新生成时仍能准确追踪原始执行。Ruby SDK 的 `CybrosAgent::InputMaterialization` 负责消费重放分页，并支持在事件保留期产生空洞时通过回调回退查询物化读取端点。

对于已被消费的介入指令，精确的输入 UUID、Run UUID 与 `task_key` 共同锁定消费它的具体 Task，但这并不证明模型采纳了该修正指令，也不证明该模型请求最终成功。仅凭队列中找不到某条 Input 不能推断它已被消费：若缺少匹配的保留物化事件或取消事件，其处理结果应视为未知。不含目标字段的早期受理或删除事件无法确立锁定目标关系。

**`input_blocked`** 携带 `blocked_reason`：表示出队拒绝原因，或 `run_held`（当前末尾轮次处于挂起待处理状态，且该输入早于挂起发生或寻址给另一位回答者）。

**`turn_created`** 在所有轮次类型上均携带 `answering_user_public_id`：在回复轮次上标识实际作答者，在普通消息轮次或压缩摘要轮次上则记录创建时刻该会话的默认回答者。

**`context_trimmed`** 仅在提示词组装裁剪掉部分历史时播报，携带 `history_selected`、`history_skipped` 与 `history_skipped_reason`。未发生裁剪的组装无需额外事件，封存请求本身即为其完整证据。

**`context_compacted`** 表示已针对装不下的上下文启动修复：携带 `mode: prune|kernel|delegate`、`trigger: usage|wall|overflow|manual|fallback`、`run_public_id` 与 `turn_public_id`；在轮次间压缩时携带追加的摘要轮次标识 `summary_turn_public_id`；在 Run 驱动轮次的内部模型轮次上携带 `task_key`，若执行了摘要还携带 `summary_task_key`。两类宿主共用同一事件结构与同一构建器。`fallback` 事件表示委托摘要无人应答超时后，内核替补追加了一次自有摘要器，并额外携带 `fallback_from`（已过期委托任务的 key）以及 `fallback_reason`（`tool_timeout` 或 `tool_uncertain`）。

**`default_runner_changed`** 是宿主偏好变更事件，携带 `{executor_public_id, previous_executor_public_id?, by}`，新执行器可为 `null`。该变更不会重新派发任何已受理任务。

**`task_readdressed`** 会清空挂起审批任务上的 Agent 投递地址而非使该任务失败，从而让人类成员侧的审批入口依然可以正常决策（见 [Runs](runs.md)）。它不会改变任务的 Runner 目标。

**`task_deadline_extended`** 是宿主事件流上的 Run 级事件：表示当前认领者延长了自身挂起任务的截止时间，载荷为 `{task_key, deadline_at, by, timeout_ms}`，其中 `by` 为认领者的公开 UUID（见[执行器收件箱](executor-inbox.md)）。

**`access_changed`** 是宿主级事件：表示访问权限载体已被整体替换，载荷为 `{default, entries: [{user_public_id, level}], by, kind}`，其中 `by` 为调用者公开 UUID，`kind` 为其主体类型（`human` 或 `agent`）。权限集合未发生实际变化时绝不播报事件。

**`conversation_link_changed`** 在[会话通信链接](conversation-links.md)建立或关闭时，在两端会话各自的事件流上播报，载荷为 `{link_public_id, state, close_reason?}`。

**`conversation_taken_over`** 是宿主级事件，当人类成员原地分离并接管子智能体会话子树时播报（见[人类接管](conversations.md#human-takeover)），载荷为 `{conversation_public_id, parent_conversation_public_id, taken_over_by_public_id, taken_over_at}`。

**`conversation_ended`** 是持久化的宿主生命周期事件：业务行更新与事件写入在同一事务中提交，确保消费端可通过重放可靠恢复生命周期变迁。载荷为 `{reason: archived | tombstoned, conversation_public_id}`，在归档与 `DELETE` 操作各自的事务中，对子树内被打标的每一个成员会话分别播报（各自携带该成员自身的 UUID）。对于墓碑删除（`tombstoned`），该事件是其事件流永远承载的最后一条记录：Action Cable 会立即推出它，下一次 HTTP 轮询即返回家族统一的 `404`，随后由后台回收任务物理销毁数据行。归档（`archived`）后的事件流依然可读，且已受理的工作仍可在归档会话中继续结算完成；负责执行跟进或结果投递的消费端应穿过归档事件继续运行直至工作定稿。可见性变为已归档并不代表执行已完成或已停止。取消归档（unarchive）不播报新事件，并保留历史归档事件；历史归档事件绝不会终止执行消费端。

**`handle_changed`** 是整个事件字典中唯一属于成员自身的事件，不会出现在会话或 Run 任一宿主的事件流上。当成员修改句柄名称时播报 `{user_public_id, old, new}`，记录在该成员自有资源行上（见[当前成员档案](profile.md)）。

`turn_status`、`turn_variant`、`task_status`、`round_result`、`usage` 与 `attention_required` 是由 Run 驱动轮次产生的事件项，通过 `task_key` 关联定位（见 [Runs](runs.md)）。

## 会话宿主上的 turn_status {#turn-status-on-a-conversation-host}

`turn_status` 可承载轮次（Turn）状态或底层 Run 状态，其中顶层 `status` 字段为可选。

**收敛器（converger）**在每次定稿结算后播报 Turn 行状态：`{turn_public_id, turn_kind, variant_public_id, run_public_id, status, variant_status, failure_reason_key?}`；若处于挂起待处理（hold）状态，还会附带 `error_key`（最新失败原因）与 `blocked_task_keys`（可供裁决者操作的任务键列表）。其中 `status` 是整个 Turn 的定稿状态，而 `variant_status` 是当次候选样本自身的终态，因此当重新生成失败而原回答保留时，会播报 `status: "completed"` 与 `variant_status: "failed"`。

**被模型拒答的回复**即便底层接口调用顺利返回，仍属于失败样本：`variant_status` 为 `failed`，`failure_reason_key` 为 `model_refused`，同时附带 `finish_quality`（`refused | blocked`）以及供应商返回的 `refusal_category`（供应商未提供时省略）。它绝不会覆盖已完成的旧候选回答，也绝不会推进 `context_revision`。当回答者档案配置的回退链自动换模型重问时，同一条 `turn_status` 事件会标记 `status: "running"` 并携带 `model_change {from, to, reason: "model_refused" | "provider_overloaded", category?}`——与新回退候选的 `turn_variant` 事件配对，作为该次模型切换的唯一状态播报。

**手工编辑与候选激活**会发布当前 Turn 的 `status` 与被选中候选的 `variant_status`，即使切换到另一个已完成的候选回答并未改变 Turn 顶层状态也会照常发布。

**底层 Run** 在自身锁保护下每次写入状态时都会播报其实时位置：`{turn_public_id, turn_kind, variant_public_id, run_public_id, run_status, failure_reason?, attention_reason?}`，且**不带** `status` 字段。消费端遇到缺失 `status` 的事件时，应将其视为底层运行进展通知而非 Turn 状态迁移。无底层 Run 的直接回复不包含任何 Run 相关键。

**`turn_kind`**（即轮次行自身的 `kind`）会随会话宿主播报的每一条 `turn_status` 一并下发：涵盖物化启动时的 `running`、底层 Run 状态播报、收敛器定稿、重新生成、取消、编辑以及激活。普通回复上该值为 `direct_reply`，内核自动插入的轮次间摘要上该值为 `compaction_summary`，因此排在摘要后面提交了输入的消费端无需额外读取轮次详情，就能把摘要器的 Run 与自己轮次的 Run 区分开来。

## 事件项身份标识 {#item-identity}

由 Run 播报的每一条事件都携带 `run_public_id`；在会话宿主上，它还会同时携带该 Run 所属候选回答的 `turn_public_id` 与 `variant_public_id`，哪怕当前正在运行的是另一个轮次或另一个重新生成候选也是如此。这些字段标识的是**事件来源**，而非界面当前正在展示的回答。任务粒度的事件还会携带仅在源 Run 内局部唯一的 `task_key`。独立 Run 没有轮次或候选回答标识，无工具直接回复则没有 Run 标识。

## 保留期与序列空洞 {#retention-and-gaps}

在会话存续期间，事件记录会在 30 天后过期清理，即使某个轮次仍在运行也不例外。事件过期绝不会回拨序列号分配器，因此消费端上次记录的序列号之后可能出现序列空洞。已过期的事件无法通过重放找回：一旦发现空洞，请从持久化时间线和 Run 任务列表重新同步状态，切勿把事件流当作永久归档存储。

## 文本流（Transcript feed） {#the-transcript-feed}

事件流告知轮次推进到了哪一步；同一频道上的 `items: "transcript"` 则实时传递轮次正在说出的内容。每个宿主对应一条统一流——直接回复与 Run 驱动轮次发布在会话频道上，独立 Run 发布在其自有频道上（见 [Runs](runs.md)）——统一采用包含三类消息的封闭字典。

### 回复运行期间的增量帧 {#deltas-while-a-reply-runs}

包括 `text_delta`（`text`）、`reasoning_delta`（`kind`、`text`）、`tool_call_started`（`call_id`、`name`，在工具调用首个分片到达时立即发布，方便界面在参数流式生成完毕前先行渲染调用行）、`tool_call_arguments_delta`（`call_id`、`delta`）以及 `stream_reset`。每条增量帧均标明其所属的 `turn_public_id` 与 `variant_public_id`。

`stream_reset` 携带 `reason` 字段：

| 原因（`reason`） | 含义 |
| --- | --- |
| `retry` | 瞬态错误重试丢弃了本次尝试已流式输出的片段；请清空本地累加器，切勿将两次尝试的片段拼接在一起 |
| `refused` | 本次尝试最终被供应商拒答，内核不会存储任何拒答内容；同样请清空已累加内容 |
| `failed` | 本次尝试失败且不再重试（包括流式生成中途预算耗尽），最终回复不会保留任何半截输出 |

### 轮次或调用终态化时的已定稿任务 {#the-settled-task-when-a-run-backed-round-or-call-terminalizes}

推送 `{"type": "round", "task_key": …, "round": {…}}` 与 `{"type": "call", "task_key": …, "call": {…}}`，在增量帧所使用的同一个 `task_key` 下，直接携带与 Run 分页文本记录接口完全一致的行投影。

### 执行定稿或选中已完成候选后的已定稿轮次 {#the-settled-turn-after-execution-settles-or-a-completed-candidate-is-selected}

推送 `{"type": "turn", "turn": {…}}`，在其 `turn_public_id` 下携带与 `GET …/turns` 分页接口完全一致的轮次投影——让封存定稿的完整正文直接作为流事件替换客户端累加器，无需每个客户端自行发起额外 HTTP 读取来实现收敛替换逻辑。由 Run 驱动的轮次快照还会包含该 Run 的 `rounds`。

顶层 `variant_public_id` 标识刚刚定稿的候选回答，或经由编辑、激活操作被选中的候选回答；当该来源候选由 Run 驱动时还会附带 `run_public_id`。请注意：手动选择候选并不代表有新 Run 刚刚跑完，手工编辑产生的候选也没有底层 Run。顶层标识指明的是**本帧的触发来源**，而 `turn.active_variant` 才是当前应当展示的回答：当一次重新生成被取消或终态失败时，推送帧顶层携带的是新候选的标识，而 `turn.active_variant` 保留的则是原先已完成的旧回答。在替换某个执行流的本地累加器前，请务必先核对来源标识，防止早期候选延迟到达的快照误将正在运行的新候选覆盖定稿。

### 预览不是正文 {#a-preview-is-not-the-body}

`round.text_preview` 在设计上就是截断预览，旁边的 `text_bytes` 标明原始总字节数。真正用于替换本地累加器的是轮次的 `active_variant.content`，绝不是模型轮次的 `text_preview`：如果消费端在收到 `round` 帧时就用预览覆盖正文，用户正在阅读的长回复就会被静默截断。对于独立 Run，流中根本不存在 `turn` 帧——增量片段本身就是全部输出，后续没有额外正文帧。

所有文本流消费端都必须回答的三个核心问题——如何处理增量片段、如何处理 `stream_reset`、如何用定稿正文替换累加器——已在 Ruby SDK 的 `CybrosAgent::Api::TranscriptAccumulator`（`accumulate`、`reset`、`replace_on_settle`）中给出了标准实现。自行实现累加器的客户端必须同样处理好这三点，且必须按实际累加字节计数，而不能与有界缓冲区做前缀比对：被限制在 N 字节的窗口保留的是长回复的尾部，一旦回复超过 N 字节，`settled.start_with?(preview)` 必然为假。

### 此流不做持久化 {#nothing-here-is-durable}

文本流是实时尾部流，不是持久化日志。在回复生成中途才建立订阅的客户端只能收到订阅建立之后的后续帧，系统不会回填此前已发出的分片；偶尔丢失一帧增量只会损失一帧的实时刷新延迟，绝不会丢失业务事实：候选回答及其正文才是权威记录，已知轮次 UUID 时可通过 `GET …/turns/{public_id}` 恢复，未知 UUID 时可通过时间线窗口发现轮次。

处于 `hidden` 或 `concealed` 状态的轮次不会出现在文本流中（包括其底层 Run 的模型轮次），正如它们默认不出现在时间线上一样；标记为 `hidden` 的任务在两类宿主上也均不推送。这仅抑制会话内容展示，不影响底层执行：后台结果照常持久化，持久化任务事件与 Run 自身的追踪记录依然完整保留。

由 Run 驱动的轮次，其各模型轮次统一在所属会话的频道上流式推送：其增量帧以及定稿的 `round`、`call` 帧除了携带 `turn_public_id` 与 `variant_public_id` 外，还会额外附带 `run_public_id` 与 `task_key`。这两个附加键在无工具直接回复中不存在；而在独立 Run 宿主自有频道上，不存在的则是 `turn_public_id` 与 `variant_public_id`。

## 进度流（Progress feed） {#the-progress-feed}

同一频道上的 `items: "progress"` 实时传递当前正在发生的执行进展：每个宿主一条流（独立 Run 使用其自有频道，见 [Runs](runs.md)），统一使用 `{frame}` 外层封装（绝不使用 `{event}`）。进度流共有五种帧类型，统一定义在契约包（`conversations.json#/progress_frame_types`）中：

| 帧类型 | 携带字段 | 含义 |
| --- | --- | --- |
| `round_started` | `task_key`、`mainline`、`attempt`、`model`、`request_bytes` | 已发起一次模型调用尝试 |
| `step_started` | `task_key`、`tool_name`、`status` | 工具任务行已派发、开始运行或进入审批挂起 |
| `step_claimed` | `task_key`、`tool_name`、`executor_public_id` | 某个执行器已认领该工具任务 |
| `executor_progress` | 见[执行器宣告](executor.md) | 当前认领者上报的自定义进度信息 |
| `process_output` | 见[执行器宣告](executor.md) | 后台子进程打印了新输出 |

受审批门控的工具调用会先后发送两次 `step_started`（先挂起等待审批，获批后再释放派发），客户端按 `task_key` 原地更新（upsert）该调用的实时状态即可。

每一帧都携带宿主键：任务类帧携带 `run_public_id` 与 `task_key`，在会话宿主的内核帧上还附带 `turn_public_id` 与 `variant_public_id`；进程输出帧携带宿主的 `conversation_public_id` 或 `run_public_id`，外加 `process_id` 与 `executor_public_id`，而其私有的源认领令牌绝不会下发到进度流中。所有进度帧均包含毫秒级时间戳 `at`。

只有当某一时刻的进展尚未体现在任何持久化行或已定稿流条目中时，系统才会发出进度帧。模型轮次或工具调用的结束绝不会发送进度帧——结束时刻对应的是文本流上已定稿的 `round` 或 `call` 条目，其 `started_at` 与 `completed_at` 即为精确耗时。触发上下文压缩对应的是持久化事件 `context_compacted`。无工具直接回复只播报 `turn_status`、文本增量帧和已定稿的 `turn` 条目，不产生任何进度帧。

文本流的所有铁律在此同样适用：不做任何持久化，进度帧不落库也绝不重放；进度帧绝不创建新业务行，它只描述时间线窗口已暴露的任务行或任务读取接口已指明的认领者；完成态优先，已定稿快照会直接取代实时进度标记；并且它同样是尾部流，订阅者只看到订阅之后发生的帧。`hidden` 任务不会进入进度流，会话宿主上处于 `hidden` 或 `concealed` 状态的轮次同样会静默其底层 Run 的所有进度帧。

## 状态码 {#status-codes}

| 状态码 | 错误码 | 说明 |
| --- | --- | --- |
| `200 OK` | — | 成功返回事件重放分页。 |
| `400 Bad Request` | `parameter_invalid` | 游标格式非法，或 `limit` 格式非法、非正数或超过 `200`。 |
| `404 Not Found` | `not_found` | 工作区或会话对调用者不可见。 |
| `429 Too Many Requests` | `rate_limited` | 事件重放请求配额耗尽（见[速率限制](../rate-limits.md)）。 |
