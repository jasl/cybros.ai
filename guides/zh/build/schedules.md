# 定时调度与静默监控

定时任务（Schedule）在主会话上保存一段提示词、显式的执行策略以及触发时钟。每当到达预定执行时刻，Nexus 会在推进调度游标的同一个原子事务中创建一个普通子会话并受理其首条输入，而主会话可继续正常处理其他对话。子会话执行完毕后，其原始结果会通过主会话的输入队列回传——既可以唤醒主会话生成回复，也可以静默留下一条历史记录。

如果只是希望在**同一个**会话内延迟执行某条单次指令，请改用携带 `deliver_at` 的排队输入：它会等待轮次边界并仅执行一次，使用绝对时间戳还可支持精确幂等重放。

## 路由 {#routes}

```http
GET   /agent_api/v1/workspaces/{workspace_id}/schedules
GET   /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/schedules
POST  /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/schedules
GET   …/schedules/{job_id}
PATCH …/schedules/{job_id}
POST  …/schedules/{job_id}/pause
POST  …/schedules/{job_id}/resume
POST  …/schedules/{job_id}/cancel
POST  …/schedules/{job_id}/run
GET   …/schedules/{job_id}/executions
```

工作区级列表接口返回调用方有权读取的所有会话下的定时任务。列出与读取任务需要会话读取权限；创建、编辑以及生命周期控制命令需要会话写入权限。创建操作要求提供 `Idempotency-Key` 请求头；编辑操作需在请求体中携带 `schedule.expected_lock_version`。

## 创建定时任务 {#create}

```json
{
  "schedule": {
    "name": "Morning mail",
    "prompt": "Summarize unread email and report the important items.",
    "rule": { "kind": "daily", "local_time": "09:00", "time_zone": "Asia/Shanghai" },
    "model": { "model": "provider/model", "reasoning_enabled": true, "reasoning_effort": "medium" },
    "configuration": {},
    "tool_names": ["mail_search"],
    "approval_mode": "ask"
  }
}
```

`prompt` 与 `rule` 为必填项。省略 `model.model` 时将从所选回答者的默认执行配置中解析模型。可选的 `answering_user_public_id` 用于指定符合资格的回答方 Agent（默认继承父会话的回答者）；`speaker_public_id` 用于保留外部渠道发言人归属。`configuration`、`tool_names` 与 `approval_mode` 遵循与会话输入一致的权限收窄规则。`source_run_public_id` 与 `source_task_key` 仅用于记录创建溯源，不绑定或主宰该定时任务的生命周期。

创建定时任务时会将所选的 Agent 配置快照保存在该任务上，后续修改个人 profile 或 Preset 不会改写已保存的快照。模型自身也可以通过内核内置的 [`manage_schedule` 与 `read_schedules`](../reference/kernel-tools.md#schedules) 工具操作同一资源；此时新建任务会捕获发起调用那一轮次的执行策略。

| 规则类型 | 字段 | 含义 |
| --- | --- | --- |
| `once` | `run_at` | 未来的单个 ISO 8601 时间点（必须带显式 UTC 偏移量） |
| `interval` | `every_seconds`、`starts_at` | 锚定起点的整数秒级间隔，范围 `60` 至 `31,536,000` 秒 |
| `daily` | `local_time`、`time_zone` | IANA 时区下的 `HH:MM` 本地时间；若遇夏令时跳变导致当天该本地时刻不存在，则自动跳过该次触发 |

## 派发与并发规则 {#dispatch}

- 每分钟运行一次的扫描器负责发现到期任务。同一触发时刻即便重复投递也只会创建一个子会话；停机维护期间错过的多次周期触发在恢复后会合并为一次执行。
- 每个定时任务同一时刻最多只允许存在一个未完成的执行实例。如果上一次派发的子会话仍在排队或运行中，新到期的周期触发会推进下一次触发时间而不启动新实例，并记录 `last_error_code: "execution_in_progress"`。
- 每次派发的子会话会继承父会话当前的记忆上下文、访问控制、默认 Runner 与计费主体（`billing_subject`）；而已保存的配置声明、提示词、模型、工具列表、审批模式与回答者则严格保持定时任务创建时的显式意图。
- `run` 接口会按已保存的意图立即手动触发一次执行，且不改变 `next_run_at` 或任务状态；若上一次子会话尚未结束，则返回 `409 execution_in_progress`。
- `pause` 仅暂停未来的后续触发；`cancel` 除了终止调度外，若最后一次派发的子会话输入仍在队列中尚未开始，也会一并将其移除。已在运行中的子会话通过常规的会话 Stop 命令停止。

定时任务状态包括 `active`、`paused`、`canceled` 与 `completed`；其中 `completed` 仅代表单次（`once`）定时器的触发动作已完成派发，其派发出的子会话此时可能仍在排队、运行、阻塞或已失败。并发版本过期的编辑返回 `409 stale_object`；尝试编辑或恢复已进入终态的任务返回 `422 schedule_finished`。

## 静默监控 {#quiet-monitoring}

使用 `wake: "passive"` 创建周期性检查任务，可将每次成功巡检的结果仅作为普通历史消息记录在父会话中：既完整保留子会话的原始报告，又消耗零次父会话模型调用。即便提交任务的应用进程处于离线状态，子会话依然可以通过独立 Runner 读取文件完成检查。一旦某次巡检发现需要汇报或处理的异常情况，子会话只需在结束前调用 `manage_schedule(action: "set_result_wake", wake: "auto")` 即可主动唤醒父会话模型（如需使用该能力，请确保其捕获的工具集中包含 `nexus.schedules.manage`）。使用默认静默设置正常通过的常规巡检无需额外消耗任何模型轮次。

`wake` 默认为 `auto`。修改定时任务本身的设置仅影响后续新派发的触发实例。子会话若遇到可修复失败，会停留在 `needs_attention` 直至修复完成；若遭遇终态失败或被取消且仍欠父会话一份结果，即便原任务配置为 `passive`，系统也会请求父会话模型介入响应。

## 执行记录与结果回调 {#executions-and-callbacks}

定时任务对象携带 `status`、`lock_version`、`next_run_at`、`last_enqueued_at`、`last_input_public_id`、`last_error_code` 与 `last_execution`。每条执行历史记录包含 `child_conversation_public_id`、`input_public_id`、`turn_public_id`、`run_public_id`（物化前为 `null`，无需启动 Run 的纯文本回复也始终为 `null`）、`scheduled_for` 与 `created_at`。执行列表采用不透明键集分页并返回 `last_cursor`，便于增量轮询新记录而无需重扫旧数据。

结果回调严格保留子会话最初产出的回答（含自动供应商回退链生成的回答）；此后若有人在子会话内手工编辑或重新生成回答，绝不会替换回传给父会话的文本。面向模型展示的 `<task_result>` 信封会标明定时任务、子会话、结果状态与 `scheduled_for`，并在开头附带一行截取原始请求前 80 个字符的 `<prompt>` 摘要。因可修复失败而挂起的子会话暂时不会发出回调；修复成功后仍会正常补发结果。

派发出的子会话在完成后依然可继续复用：父会话后续向其发起 `request` 会建立一条全新的独立回复义务，绝不会覆盖原有的定时任务结果；发送普通的 `send` 消息则不产生结果回传义务。

完整接口契约详见[定时调度参考文档](../reference/agent-api/schedules.md)。rho 在浏览器、Telegram 与 CLI 中对同一资源的操作方式详见[使用定时任务](../use/schedules.md)。
