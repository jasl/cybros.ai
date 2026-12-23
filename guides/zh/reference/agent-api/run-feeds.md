---
title: "Run 事件与流"
description: "Run 的持久化事件流、其记录的每一类事件项，以及其自有频道上的瞬态演进记录流与进度流。"
---

# Run 事件与流

统一的宿主事件平面：每个 Run 都将事件记录到其所属宿主的事件流中。

独立 Run（standalone run）自身即为宿主，因此 `GET …/runs/{id}/events` 与 `RunEventsChannel` 在 `resource: {type: "run", public_id}` 下提供其事件流。会话托管的 Run（conversation-hosted run）则将事件记录到所属会话的事件流中（[会话事件与实时流](conversation-feeds.md)），位于 `resource: {type: "conversation"}` 下，并在每条事件项上携带 `run_public_id`、`turn_public_id` 与 `variant_public_id`。即使后续轮次或重新生成已经开始，后台工作产生的事件仍保留原发起 Run 的这组身份标识，不会跟随当前展示的候选回答改变。独立 Run 的事件项仅携带 `run_public_id`，不含 Turn 或 Variant 键。

访问会话支撑的 Run 自身的事件地址会返回 `409 conversation_hosted`，WebSocket 频道也会以同样原因拒绝订阅：若在单个 Run ID 下直接透出整条会话的事件流，订阅者就会收到其他轮次的事件项。

## 路由 {#routes}

```http
GET /agent_api/v1/workspaces/{workspace_public_id}/runs/{run_public_id}/events
WS  /agent_api/v1/cable
```

## 事件重放 {#replay}

两类宿主共用同一套事件词表、同一个 `cvei` 游标前缀以及统一的 30 天过期清理窗口。序号在每个宿主内部从 1 开始连续分配，且在旧事件项过期后绝不复用，因此即便 Run 仍在运行，重放出现序号跳变也代表早期历史已过期清理。错过保留窗口的跟随者应直接从持久化任务与输出刷新状态；事件重放无法找回已过期的条目。

事件项在 REST 接口与 Action Cable 频道上的渲染结构完全一致，同一套断线重连算法可同时服务两者。事件记录按事务一次性写入，因此同一次逻辑变更（例如一次取消同时更新了 Run 状态及其结算的所有任务）会作为序号连续的单个信封送达。

事件项只是重放凭据而非权威主记录：任务行及其输出才是持久化事实，当 Run 长期存活时，事件项会在 30 天后过期清理。

## Run 记录的事件项 {#what-a-run-narrates}

Run 的事件项类型取自[事件字典](../events.md)列出的统一闭合词表。其中 `input_*` 与 `context_compacted` 由两类宿主共享；该词表中的其余类型不会出现在独立 Run 宿主上。

### turn_status {#turn-status}

表示 Run 当前所处的位置，每次在 Run 锁下写入 Run 状态时都会记录，包括无人主动发起的被动变更（例如挂起等待、权限切断或排空升级）。载荷为 `{run_public_id, run_status, failure_reason?, attention_reason?}`，其中 `run_status` 取 Run 行自身的状态值（`pending | running | paused | needs_attention | canceling | completed | canceled`）。

在独立 Run 上，同一次写入还会附带轮次形态字段 `status` 与 `failure_reason_key?`，因为独立 Run 的行本身就是唯一事实，没有任何外层记录会与之冲突。在会话宿主上，事件则携带 `turn_public_id` 与 `turn_kind`——即 Turn 行自身的 `kind`（常规回答为 `direct_reply`，内核在轮次间生成的摘要为 `compaction_summary`，等待用户轮次结果的跟随者靠它区分摘要器 Run 与正式回答 Run）——而不携带 `status`，因为会话 Turn 的状态迁移由收敛器在会话锁下通过其自身的 `turn_status` 事件统一记录。

读取规则：存在 `status` 表示轮次状态发生了迁移；不存在则表示这只是一条 Run 状态变更通知，并未触发轮次状态迁移。轮次形态下的 `failed` 是一种电平状态：处于 `needs_attention` 的 Run 会渲染为 `failed`，一旦执行重试或提交回答又会重新记录为 `running`。

### task_status {#task-status}

每次任务状态迁移（包括任务诞生）时都会发出 `{task_key, kind, lifetime, wake, status, after?, on_failure, error_key?, failure_resolution?, approval?, model_change?}`——仅消费事件流的订阅者正是通过它获知新追加的任务。

`on_failure` 随事件一并下发，使订阅者无需拉取完整执行轨迹即可按相同规则计算待裁决候选：策略为 `absorb` 的失败不会留下待处理标记。`approval` 为任务读取视图中的 `{origin, decided_by?, decided_at}` 结构，自做出审批决定的那次状态跨越起出现；若审批被拒绝，会先在一条事件中记录任务失败，再在紧随其后的下一条事件中记录审批决定事实。

`after` 是任务声明挂载的依赖列表——对应执行轨迹行上的 `after`，根节点不携带——并在每条事件项上随行返回；当某个分支前向重绑到排队中的轮次使其 `after` 增长时，系统会再次发出该排队轮次的事件。执行轨迹中的 `waiting_on` 是实时派生的动态字段：订阅者可根据持有的 `after` 与各任务状态自行推算，事件项上绝不携带该字段。

自动模型切换会携带 `model_change: {from, to, reason, category?}`，包含完整的 `provider/model` 引用，以及触发切换的模型拒绝、可重试供应商故障耗尽或不可用原因。切换目标严格沿该次执行已捕获的候选列表中下一个允许的路由推进，绝不读取回答方档案当前的默认模型或当前回退配置。

模型切换作用于下一次执行。任务自身的 `result` 会保留同一事实，但省略 `to`（因为任务行自身的 `model` 字段已标明目标模型）。此前的 `round_result` 事件项仍保留实际发起那些调用的模型；事件历史完整记录了历次切换序列。可选的 `model_skips: [{model, reason}]` 列出未发起供应商调用即跳过的候选，或因已捕获约束而被排除的候选。

### task_readdressed {#task-readdressed}

`{task_key, role, executor_public_id?, deadline_at, detail?}` 记录从挂起待批的审批任务上撤回不可用的 Agent 投递地址，同时保留人类成员的审批决策入口。它不会迁移该任务的 Runner 目标；宿主默认 Runner 变更会单独发出 `default_runner_changed`。

### task_deadline_extended {#task-deadline-extended}

`{task_key, deadline_at, by, timeout_ms}`：表示该任务的当前认领者延长了其挂起期限（[执行器收件箱](executor-inbox.md#extend)），唯一截止时钟推进至 `deadline_at`。`by` 为认领者的公开 ID，`timeout_ms` 为其请求的延长时间，观察者可据此展示“Runner 请求延长 N 分钟”。

### round_result {#round-result}

模型步骤结算时发出 `{task_key, status, model, finish_quality?, refusal_category?, error_key?, error_detail?, input_truncation_suspected?}`。

`error_detail` 记录供应商返回的摘要——HTTP 状态码与说明语句，以及供应商给出的错误码和类型（若有），绝不包含原始响应体——与失败任务上 `error.detail` 携带的文本一致。异常生成结束会携带 `status: failed`、`finish_quality: error`、`error_key: provider_error`，并在诊断信息中标明结束原因词。

当生成被拒绝或拦截（`finish_quality: refused | blocked`）时，`round_result` 记录供应商的答复，而任务状态反映工作最终的落点：此时调用本身并未发生通信故障，因此不含 `error_key`；`refusal_category` 为供应商返回的分类词（未提供时省略）；`error_detail` 为供应商面向人类给出的解释；旁侧的 `status` 则为任务的 `failed`（此时任务上的 `error.detail` 是内核专门写给下游读取模型的说明句），若已捕获的回退链将其重新入队则为 `waiting`。同一请求绝不会自动重发给同一个模型，但人类成员可以手动指定另一个模型发起重试。

仅当该轮次上报的输入 token 数少于其来源轮次，且差值超出其自身尾部所能解释的范围时，才会出现 `input_truncation_suspected` 且值为 `true`。

### usage {#usage}

`{task_key, input_tokens, output_tokens, reasoning_tokens?, total_tokens, cache_read_tokens?, cache_creation_tokens?}`，随其计费所属的模型轮次一并追加。缓存计数器反映该轮次自身的前缀复用情况：带工具的 Run 每一轮都会重发完整前缀，若演进记录无法展示缓存命中，便无从调优成本与延迟。

### attention_required {#attention-required}

`{reason, blocked_task_keys, blocked_task_overflow?}` 是提示人工或上层介入的信号。`reason` 取值为 `halt_failure | deliverable_unresolved | awaiting_human | approval_required` 之一，并附带可供裁决者重试或放弃的任务键、待回答的问题任务键，或待批准/拒绝的工具调用任务键。事件上不携带截止时间——失败挂起（hold）没有倒计时，而提问或待批调用的 `deadline_at` 存储在各自的任务行上。任务键列表最多包含 32 项，超出部分计入 `blocked_task_overflow`；需要全量列表时可读取 Run 执行轨迹。

等待任务（await）服务于编写它时所带的问题。对于任何编写时带有提示词的任务类型，`GET …/tasks/{key}` 都会返回 `prompt`——即内核封存为该节点输入的文本：对于 `await_task` 是问题内容（模型调用 `ask` 时所写），对于模型步骤则是编写或客户端追加的提示词。内核拼接的延续轮次没有编写输入，因此不带 `prompt`；工具任务的编写输入则位于 `tool_input`。解决令牌（`resolution_token`）绝不会出现在这里，它只随创建者的回执返回。

### input_materialized {#input-materialized}

当已绑定的输入真正落入某轮封存请求时发出 `{input_public_id, queue_position, task_key, run_public_id}`；在会话宿主上还会额外携带 `turn_public_id`。

如果 Run 结束时（因停止、取消、完成或被替换）某条已绑定的介入输入（steer）仍未落地，系统不会将其丢弃，而是通过 `input_edited{state: pending, reason: steer_target_settled}` 将其释放回待处理队列。挂起等待（hold）不会释放任何输入：挂起前输入的 steer 保持绑定，随重试一并落地。

当系统进入静默收敛态（quiescence）且发现排队中的后续输入时，会先绑定队列头部的输入并发出 `input_edited{state: steering, reason: follow_up_bound}`，随后由内核再种下一轮主线模型任务供其落地——因此排队输入必定在轮次形态进入 `completed` 之前落地，绝不会落在其后。

### context_compacted {#context-compacted}

当某个模型轮次因体积超限完成压缩修复时发出 `{turn_public_id?, run_public_id, task_key, summary_task_key?, mode, trigger}`：其中 `task_key` 是被压缩适配的轮次，`summary_task_key` 是它所等待的摘要任务（剪枝模式不追加任务，故无此字段），`mode` 取 `prune | kernel | delegate`，`trigger` 取 `usage | wall | overflow | manual | fallback`；在会话托管的 Run 上还会附带 `turn_public_id`。

`fallback` 事件表示委托摘要工具无人应答而过期后，内核替补追加了一次内置摘要器任务，事件中额外携带 `fallback_from`（已过期的委托任务 key）与 `fallback_reason`（`tool_timeout | tool_uncertain`）。

这是外部观察者唯一无法自行推算出来的修复动作：原轮次暂停，一个无人手工编写的任务突然出现，紧接着下一轮便不再基于原有历史、而是基于摘要或清空后的工具结果作答。轮次之间的自动修复在会话流中也会发出同名事件，只是用 `summary_turn_public_id` 替代了任务键（[会话上下文估算](conversation-context.md#automatic-repair)）。

## 订阅频道 {#subscribe}

使用 `{workspace_id, run_id, items?: "events"|"lifecycle"|"transcript"|"progress"}` 订阅 `AgentAPI::V1::RunEventsChannel`，仅适用于独立 Run：会话托管 Run 的实时流位于其所属会话频道上，直接订阅此频道会以 `conversation_hosted` 拒绝。

`events` 推送全部持久化事件项。`lifecycle` 仅推送 `turn_status` 与 `attention_required`——即轮次当前所处状态以及何时需要人工介入，两类宿主上的裁剪口径完全一致——使同时监控大量 Run 的控制台无需解码再丢弃每一次细粒度任务迁移。

## 进度流 {#the-progress-feed}

`items: "progress"` 订阅 Run 的瞬态进度流：反映此时此刻正在发生的动作。

执行器上报的进度帧（[执行器宣告](executor.md)：当前认领下的 `bash` 实时输出尾部、保留源认领下的后台进程输出）与内核自身的三种帧共同在此流上传输。

| 帧类型 | 携带字段 | 含义 |
| --- | --- | --- |
| `round_started` | `task_key`, `mainline`, `attempt`, `model`, `request_bytes` | 已发起一次模型调用尝试 |
| `step_started` | `task_key`, `tool_name`, `status` | 工具任务行已派发、开始运行或进入审批挂起 |
| `step_claimed` | `task_key`, `tool_name`, `executor_public_id` | 某个执行器已认领该工具任务 |

受审批门控的工具调用会发送两次 `step_started`（先进入挂起，获批后再释放派发），读取方按任务键原地更新（upsert）该调用的实时状态。这三类帧记录的是那一瞬间尚无持久化行或已结算事件项承载的瞬时事实；模型轮次或工具调用的结束时刻则以 `transcript` 流上已结算的 `round` 或 `call` 快照为准，其上的 `started_at` 与 `completed_at` 即为权威起止时间。

每一帧都携带宿主标识键（`run_public_id`、`task_key`；会话宿主上旁侧还带有 `turn_public_id` 与 `variant_public_id`）以及毫秒级时间戳 `at`。外层信封为 `{frame}` 而非 `{event}`：流上没有任何内容会持久化，也不支持重放，订阅者只能看到订阅建立之后发生的帧。`visibility` 为 `hidden` 的任务在该进度流上的表现与在演进记录中完全一致——彻底静默、永不下发。契约包（`conversations.json#/progress_frame_types`）统一列出了该流的全部五种帧类型名称。

## 演进记录流 {#the-transcript-feed}

`transcript` 是面向人类阅读的实时流：在宿主之上提供单一流式视图，采用[会话事件与实时流](conversation-feeds.md)定义的统一词表。独立 Run 通过其自有频道推送；会话托管的 Run 则通过所属会话的频道推送，避免落在无人服务的 Run 频道上而丢失。

在模型轮次运行期间，该流推送 `text_delta`、`reasoning_delta`、`tool_call_started` 与 `tool_call_arguments_delta`——工具调用在首个分片到达时即宣告自身，使折叠状态的行在参数流完之前就能显示目标工具名称。当任务结算时，该流推送完整的 `round` 或 `call` 快照（与分页演进记录接口在同一 `task_key` 下返回的行完全一致）；在会话宿主上，紧随其后还会推送已结算的 `turn` 快照。

已结算的 `round` 即演进记录分页接口返回的线程行，内含 `mainline`、所属 `calls` 与 `branches`，客户端直接按 `task_key` 原地更新即可。每个条目都携带 `run_public_id` 与 `task_key` 供客户端定位更新；在会话宿主上旁侧还带有接缝所属的 `turn_public_id` 与 `variant_public_id`，而在独立 Run 宿主上则不含这两个键。

### 五条铁律 {#five-laws}

**此处一切皆非持久化记录。**传输通道拥塞绝不能导致演进记录被截断——只有当增量分片（delta）从一开始就不是权威记录时，这一点才能成立。

**增量分片绝不能凭空创建新行。**收到订阅者尚未见过的任务的增量分片时应直接丢弃，并交由分页读取接口补齐修复。

**结算快照永远优先。**一旦结算快照到达，立即完整替换此前增量分片累积的任何中间文本。

**流重置会使单次尝试作废。**供应商重试会发出 `stream_reset`，宣告该次尝试已流式输出的全部内容作废，防止跟随者把两次尝试拼接成一段回答；尚未输出任何公开内容的尝试不会发出此标记。其 `reason` 在重试时为 `retry`；当该次尝试因供应商拒绝回答而结束时为 `refused`（内核对此类输出一字不存，跟随者也应丢弃已流出的全部内容，包括已宣告的工具调用）；当尝试在中途耗尽预算失败且不再重试时为 `failed`（内核同样不保存任何部分内容）。

**该流只是实时尾部，而非历史日志。**中途订阅正在运行的 Run 的客户端只会收到订阅时刻之后发生的事件，系统绝不回填历史；历史记录通过分页窗口读取。`visibility` 为 `hidden` 的任务既不会进入分页窗口，也不会出现在演进记录流的任何一半（增量或快照）中；在会话宿主上，`hidden` 或对调用方隐藏（concealed）的 Turn 同样会静默屏蔽其下属 Run 的全部条目。

上述五条铁律的参考实现随 Ruby SDK 发布于 `CybrosAgent::Api::TranscriptAccumulator`。自行重新实现该累积器的客户端必须严格满足同样的三条处理语义——追加（append）、丢弃（discard）、结算替换（replace-on-settle）——以及同样的计数算法：有界预览保存的是尾部切片，因此结算比对时应比较累计字节计数，而非将缓冲区当作前缀做字符串匹配。
