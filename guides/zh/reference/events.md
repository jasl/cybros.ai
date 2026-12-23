# 事件字典

会话（Conversation）与独立运行（standalone Run）共用同一套封闭的事件类型词表。每条事件都通过 `resource: { type: "conversation" | "run", public_id }` 标明宿主资源，并携带在宿主内部严格递增的序号（sequence）；并非每种事件类型都会在两类宿主上同时出现。

## 持久化事件 {#durable-events}

| 事件类型（Type） | 载荷字段（Carries） | 含义 |
| --- | --- | --- |
| `input_accepted` | `origin`, `authored_by: { kind, handle, display_name }`, `answering_user_public_id`, `sender_conversation_public_id`, `deliver_at`, `run_public_id`, `task_key`, 可选 `expected_steering_run_public_id` | 一条输入已被接受 |
| `input_edited` | `deliver_at`, `reason: follow_up_bound \| steer_target_settled` | 输入被编辑修改，或因内核状态转换重新调整了投递时机 |
| `input_deleted` | `input_public_id`, `queue_position`, `steer_canceled`, 可选 `expected_steering_run_public_id` | 输入已被移除 |
| `input_materialized` | `input_public_id`, `queue_position`, `turn_public_id`, `variant_public_id`, `run_public_id`, 以及消费 steer 时的 `task_key` | 输入物化为新轮次（Turn），或介入指令（steer）已编入模型请求 |
| `input_blocked` | `blocked_reason` | 队列排空被拒绝，或因 `run_held` 阻塞 |
| `turn_created` | `answering_user_public_id` | 新轮次已创建 |
| `turn_status` | | 轮次状态发生变更 |
| `turn_variant` | | 新增、切换激活或编辑了某个候选回答（Variant） |
| `task_status` | | Task 状态发生变更 |
| `round_result` | | 单轮模型调用（model round）已落定 |
| `usage` | | 单次调用尝试的用量已完成记录 |
| `attention_required` | `reason`, `blocked_task_keys` | Run 需要人工介入：`halt_failure`、`awaiting_human`、`deliverable_unresolved` 或 `approval_required` |
| `context_trimmed` | `history_selected`, `history_skipped`, `history_skipped_reason` | 提示词组装因窗口限制跳过了部分历史消息 |
| `context_compacted` | `mode: prune \| kernel \| delegate`, `trigger: usage \| wall \| overflow \| manual \| fallback`, `run_public_id`, `turn_public_id`, `summary_turn_public_id` 或 `summary_task_key`, `fallback_from`, `fallback_reason` | 上下文压缩修复已就绪生效 |
| `fork_created` | | 已创建会话分支（fork） |
| `visibility` | | 可见性发生变更 |
| `soft_delete` | | 轮次或输入被软删除 |
| `turn_deleted` | | 轮次已被删除 |
| `reasoning_replay_downgraded` | | 当前会话已关闭推理轨迹重放 |
| `default_runner_changed` | `executor_public_id`, `previous_executor_public_id`, `by` | 会话默认 Runner 已变更；已接受的存量 Task 不会重新路由 |
| `task_readdressed` | `task_key`, `role`, `executor_public_id`, `deadline_at`, `detail` | 挂起审批项的 Agent 投递地址已被撤回；人类审批入口依然可用 |
| `task_deadline_extended` | `task_key`, `deadline_at`, `by`, `timeout_ms` | 当前认领者延长了其持有的挂起截止时间 |
| `access_changed` | `default`, `entries: [{ user_public_id, level }]`, `by`, `kind` | 会话访问权限载体已被整体替换 |
| `conversation_link_changed` | `link_public_id`, `state`, `close_reason?` | 双向会话通信链接已开启或关闭 |
| `conversation_taken_over` | `conversation_public_id`, `parent_conversation_public_id`, `taken_over_by_public_id`, `taken_over_at` | 人类成员已将派生的子会话就地接管为独立会话 |
| `conversation_ended` | `reason: archived \| tombstoned`, `conversation_public_id` | 会话归档或墓碑化事件；墓碑化事件流的最后一条记录 |
| `handle_changed` | `user_public_id`, `old`, `new` | 成员标识名（handle）已更改；唯一挂载在成员自身记录而非会话/Run 事件流上的事件类型 |

## HTTP 事件重放 {#replay}

```http
GET …/events?after={cursor}&limit={n}
```

返回不透明游标（Conversation 事件以 `cvei` 为前缀）、严格递增序号、`next_after`（空页时为 `null`）以及供订阅跟随者（follower）冻结追赶边界的已提交水位线 `watermark`。`watermark` 在历史事件过期清理后依然保留；如果返回空页且 `watermark` 已大于你上次消费到的序号，说明中间历史已超出保留期而无法重放。事件保留窗口为 30 天。

## Action Cable 实时频道 {#cable-channels}

| 频道（Channel） | 订阅参数（Subscription） | 消息封装（Envelope） |
| --- | --- | --- |
| Conversation events | `items: "events"` | `{ event }` — 上表列出的持久化事件 |
| | `items: "lifecycle"` | `{ event }` — 仅过滤保留 `turn_status`、`attention_required`、`conversation_ended` 与 `conversation_taken_over` |
| | `items: "progress"` | `{ frame }` — 瞬态工具与进程输出及内核耗时指标；不落盘持久化，不支持重放 |
| Transcript | | 面向单轮次或单 Task 的文本增量（delta）、重置信号与落定快照；无重放日志 |
| Run events | `items: "events" \| "lifecycle" \| "transcript" \| "progress"` | 独立 Run 在自身地址上发布的同类词表 |
| InferenceRequest events | `items: "events" \| "lifecycle"` | 直接模型请求的执行状态与用量（`lifecycle` 仅保留 `run_status` 与 `result`） |
| Executor inbox | 按执行器地址键控 | `work_available`（含 Run、task key、tool name）与 `work_canceled` |

`progress` 频道在每个内核进程内对同一键限流为每 250 ms 最多一帧；超出频率的帧会被确认接收并直接丢弃。

完整事件载荷结构、transcript 与 progress 帧词表以及保留期规则详见[会话事件与实时流](agent-api/conversation-feeds.md)和 [Run 事件与流](agent-api/run-feeds.md)。
