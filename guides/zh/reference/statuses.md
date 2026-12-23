# 状态机与错误键

## Task 状态 {#task-statuses}

`waiting | needs_approval | running | dispatched | awaiting_input | completed | failed | canceled | timed_out | uncertain | skipped`

Task 状态指明“当前正在等待谁”；Task 的类型（kind）则指明“具体在等待什么工作”。

| 状态（Status） | 当前等待对象 |
| --- | --- |
| `waiting` | 上游依赖项（dependency） |
| `needs_approval` | 审批者——停留在内核审批阶段的模型生成工具调用 |
| `running` | 内核自身：正在驱动供应商调用的模型轮次，或正在运行的内核工具 |
| `dispatched` | 内核外部持有凭据证明的执行方：已被认领的工具调用，或解决令牌已随回执发出的异步等待（await） |
| `awaiting_input` | 尚未向任何外部执行器派发、直接等待人类回答的事项：模型通过 `ask` 发起的追问 |
| `completed`, `failed`, `canceled`, `timed_out` | 终态（Terminal） |
| `uncertain` | 已被认领但不可重放的工具调用在执行器超时后未提交结果；需由人工通过 `retry` 或 `abandon` 裁决 |
| `skipped` | 因上游 `propagate` 策略失败而被跳过 |

每种 Task 类型各自声明其合法状态转换机；早于某个新增状态的旧版客户端应将未知状态视作活跃非终态。

## 失败策略（Failure policies） {#failure-policies}

`on_failure` 取值为 `propagate`（跳过尚未启动的下游后代节点；汇聚节点将该跳过视作已落定的非成功结果）、`absorb`（在写入失败结果的同时正常落定，下游依赖继续推进）或 `halt`（挂起 Run 等待人工裁决）。

因 `conversation_cost_limit_reached` 被拒绝的 `model_task`，即使其声明的策略为 `absorb` 或 `propagate`，实际生效策略也强制采用 `halt`。原声明字段本身保持不变，显式人工裁决或竞态落败分支的既有落定规则依然优先。请先调高或清除[会话成本上限](agent-api/conversations.md#cost-limits)，再显式重试该挂起的 Task，从而完整保留已完成的工具工作。

## 失败键（Failure keys） {#failure-keys}

失败的 Task 携带 `error: { key, detail? }`。完整错误键及其恢复方式详见[错误处理与恢复](../build/errors-and-recovery.md)：`approval_denied`、`approval_expired`、`tool_failed`、`tool_timeout`、`tool_uncertain`、`tool_not_served`、`invalid_tool_arguments`、`truncated_tool_arguments`、`tool_input_too_large`、`invalid_tool_input`、`unknown_tool`、`result_unstorable`、`executor_revoked`、`await_failed`、`await_timeout`、`wait_target_not_found`、`delegation_canceled`、`delegation_abandoned`、`provider_http_error`、`provider_error`、`provider_overloaded`、`provider_transient_exhausted`、`attempt_budget_spent`、`provider_model_unavailable`、`provider_context_overflow`、`context_overflow`、`compaction_unavailable_under_raw`、`history_exceeds_fit`、`model_refused`、`model_capability_unavailable`、`missing_input`、`round_expansion_refused`、`input_source_unavailable`、`foreign_tool_history`、`hook_requires_model`、`run_canceled`、`join_loser_canceled`、`join_starved`、`quorum_unreachable`。

`conversation_cost_limit_reached` 表示在该次有定价模型尝试获准放行前，会话已知累计成本已达到上限。该拒绝不会创建模型调用尝试或用量回执，也不会触发供应商故障转移（fallback）。

## Run 状态 {#run-statuses}

`pending | running | paused | needs_attention | canceling | completed | canceled`

Run 没有独立的 `failed` 状态：带原因的取消即代表 Run 失败终结，所属 Turn 则根据挂起状态或该取消原因派生出自身的失败状态。`needs_attention` 携带 `attention: { reason, blocked_task_keys }`，原因为 `halt_failure` 或 `deliverable_unresolved`（无倒计时时钟）；而在挂起时钟内等待人类处理的 `running` Run 则携带原因为 `awaiting_human` 或 `approval_required` 的 `attention`。

## Turn 与 Variant {#turn-and-variant}

一个 Turn 包含当前激活候选（`active_variant`）以及可选的正在独立运行的重新生成候选（`running_variant`）。Variant 记录其来源（`manual`、`edit`、`inference`、`run`、`import`、`fork`，或附带 `origin_variant_public_id` 的 `fallback`）及终态结果。执行明细超过保留期被清理后，`details_pruned_at` 标记底层证据已过期回收。

## Input 状态 {#inputs}

待处理（pending）、`blocked`（附带 `blocked_reason`）、已物化消费进某个 Turn（通过 `…/materialization` 读取），或已删除。投递模式（`delivery_mode`）包括：`queue`、`steer`、`steer_now`。

## Workspace 状态 {#workspaces}

`active | archiving | archived | restoring`；已删除的 Workspace 会转为墓碑（tombstone），在所有公开接口中表现为不存在。

## Conversation 状态 {#conversations}

活跃工作列表、已归档（发布 `reason: archived` 的 `conversation_ended`，可恢复）以及墓碑化（`reason: tombstoned`）。

## Schedule 状态 {#schedules}

`active | paused | canceled | completed`；其中 `completed` 仅表示一次性调度时钟已完成派发，其派生的子会话可能仍在运行中。`last_error_code: execution_in_progress` 记录因前次执行未结束而跳过的周期触发。

## Executor 状态 {#executors}

`status: active | revoked`；`presence: online | offline | not_yet_seen`（仅供界面展示，不作派发门控）；重新配对（re-pair）会推进 `credential_epoch`。

## 载荷与图规模上限 {#envelope-caps}

单次请求最多 64 个步骤（steps）；每个并发扇出（fan）及后续等待最多 32 个成员；每个模型步骤最多 33 次读取依赖；通用请求载荷上限 1 MiB；`tool_definitions` 规范化 JSON 上限 1 MiB；`compaction_policy` 与 `approval_rules` 上限各 64 KiB。
