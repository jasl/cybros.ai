---
title: "会话输入"
description: "持久化的等候队列——提交普通消息或回复请求、输入字段概览、新鲜度栅栏、内核投递以及排队输入的编辑、删除与重排接口。"
---

# 会话输入

调用者编写的每一条消息均携带 `Idempotency-Key` 通过 `POST …/inputs` 提交。受理落库的输入行构成持久化的等候室（waiting room），随后由出队调度（drain）将其物化（materialize）为会话轮次：当通道空闲时，纯消息输入会立即落为已完成轮次，而队首的 `direct_reply` 则物化为一个正在运行的助手回复轮次。

## 路由 {#routes}

```http
GET    /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/inputs
POST   /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/inputs
PATCH  /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/inputs/{public_id}
DELETE /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/inputs/{public_id}
POST   /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/inputs/reorder
```

## 创建输入 {#create-an-input}

### 端点 {#endpoint}

```http
POST /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/inputs
```

### 请求 {#request}

```json
{
  "input": {
    "kind": "direct_reply",
    "text": "optional prompt riding as the final user message",
    "model": { "model": "openai_api/gpt-6.2-sol", "reasoning_enabled": true, "reasoning_effort": "medium" },
    "configuration": {},
    "tool_names": ["read_file", "write_file"],
    "approval_mode": "ask",
    "delivery_mode": "queue",
    "deliver_in": "20m",
    "context_mode": "assembled",
    "history": { "max_entries": 20, "token_budget_share": 0.5 },
    "expected_context_revision": 4,
    "expected_tail_turn_public_id": "0198…",
    "answering_user_public_id": "@lark"
  }
}
```

### 响应 {#response}

返回 `202` 及已受理的输入行。在 24 小时幂等重放窗口内，使用相同幂等键与相同请求重试会原样返回最初的完整受理响应（包含文本、原始指令、组装意图与预编写步骤），即使该排队输入此后已被编辑修改或已被消费物化也是如此。首次受理时响应头 `Idempotency-Replayed` 为 `false`，重放时为 `true`。若用同一幂等键发送了不同的请求参数，则返回 `409 idempotency_envelope_mismatch`。

空闲会话在收到第一条就绪输入时立即启动出队处理；紧随其后的输入可复用同一次唤醒。当会话已有活跃轮次正在运行时，普通排队输入会等待当前轮次定稿结算；已绑定的 `steer` 介入指令在下一个模型调用边界生效，而 `steer_now` 则立即唤醒目标执行。每条未来定时输入都会在其设定的到期时刻获得独立唤醒。

即使某次即时唤醒意外丢失，Nexus 也会周期性扫描并重新发现已就绪的输入。每轮扫描在分页间使用固定的时间截止点，严格保留内核回执邮件（kernel mail）的优先出队顺序，并在下一轮扫描时重新检查发生变化的队首。活跃中的轮次或处于 `blocked` 状态的队首仍会推迟后续输入的物化。请妥善保存最初返回的输入 UUID，以便后续观测其最终执行结果。

输入受理接口不设独立的提示词长度硬上限：提交的内容与编译后的请求各自遵循其存储体积上限与模型窗口限制。较长的内联文本、已声明模板变量值与 `raw` 原始指令在创建和 `PATCH` 编辑时适用完全一致的校验规则；组装后超出封存存储上限的提示词在物化时会停留在 `blocked` 状态，供调用者编辑精简或删除。

## 由哪个引擎作答 {#which-engine-answers}

负责作答的 Agent 决定了本轮回复使用哪种执行引擎：若输入显式指定了 `answering_user_public_id` 则取该接收方，否则取会话存储的默认回答者。对端 Agent 发送的消息使用接收方的配置，而非发送方的配置。传入内联 `agent_configuration` 可为当次执行单独提供完整配置，而不会创建或修改回答者 User 本身。

对于对端发来的工作或寻址给非默认回答者的回复，接收方声明的 `default_model` 优先级高于会话历史模型以及请求提交的发起方模型。若该隐式预设模型当前不可用，上下文估算与物化阶段会在捕获的 `model_selection` 约束下依次扫描其捕获的有序 `fallback_models` 列表。发往会话默认回答者的普通输入则保留提交时指定的初始模型。允许切换的条件与不可用候选跳过规则详见[模型选择与故障恢复契约](models.md#model-selection-and-recovery)。

对于普通回复，只要作答 Agent 配置了显式 `tool_definitions`、导入的 `kernel_tools`、生命周期钩子，或启用了 Runner 工具导入，系统就会创建一个内核 Run 来驱动本轮。当 `runner_executor_public_ids` 非空且 `runner_tool_names` 不为 `[]` 时，即视为启用了 Runner 工具导入。不具备以上任何特性的 Agent（或人类回答者）则会直接发起单次无工具的 `conversation_reply` 模型调用。非空的输入 `steps` 同样要求使用 Run 驱动引擎；此时常规的审批模式要求依然适用，若未声明任何审批模式，物化阶段会以 `approval_mode_required` 阻塞。内核结果回执邮件（`task_result`）开启的补充回复即便在接收方 Agent 既无工具也无钩子时仍固定使用 Run 驱动，以确保其模型任务一旦失败依然支持精细化重试修复。

底层 Run 以 `running` 状态启动：第一轮（`r1`）将经输入 `tool_names` 收窄后的 Agent 工具集与组装好的请求一并封存，并冻结其压缩、生命周期钩子、审批与记忆策略。显式传入 `tool_names: []` 会在保留该 Agent Run 驱动引擎的前提下清空本轮工具。此时候选回答标记 `source: "run"`，轮次事件携带 `run_public_id`。客户端只需向会话提交 Input，无需单独调用 `POST …/runs`。

两种引擎共用完全相同的时间线组装逻辑。若输入指定 `context_mode: "raw"`，或作答 Agent 声明了 `prompt_mechanism: "raw"`，则直接使用输入自身携带的 `entries`。

## 输入字段 {#input-fields}

输入可携带的全部字段——包括附件、`kind`、`steps`、模型与接收方、投递模式与定时延迟、上下文与工具字段、内联文本、历史限制与模板变量——以及历史记录如何自适应装入模型窗口，详见[会话输入字段](conversation-input-fields.md)。

## 新鲜度栅栏与队列上限 {#fences-and-bounds}

**新鲜度栅栏（Freshness fences）。** `expected_context_revision` 不匹配时在受理阶段同步拒绝并返回 `stale_context`；`expected_tail_turn_public_id` 不匹配时同步拒绝并返回 `stale_timeline`。

**队列容量上限。** 调用者提交的队列达到容量上限时会同步拒绝并返回 `409 input_queue_full`（对端 Agent 通过 `send` 发来的消息同样计入该上限）。内核自己写入的 `task_result` 回执邮件不占用该配额，但在投递时若遇到极端满载也会触发重试而绝不丢弃。

## 内核投递（Kernel mail） {#kernel-mail}

由内核自行写入的输入——包括主回复定稿后才完成的会话级后台结果、派生子智能体会话传回的回复、多回执批量合并规则，以及回执无法运行时的降级与挂起机制——详见[内核回执投递（Kernel mail）](conversation-kernel-mail.md)。

## 阻塞的队首 {#blocked-heads}

出队调度无法处理的队首输入会以 `state: "blocked"` 持久挂起，并附带具体原因——如 `unknown_model`、`estimated_input_exceeds_model_limit`、`author_not_authorized`（原编写者已失去本会话写权限；由于编辑操作只能改内容而不能篡改编写者身份，修复途径只有删除该输入或恢复原编写者的写权限）以及前文提及的其他原因。该阻塞状态会持久化落库并在事件流上播报，同时按先进先出（FIFO）顺序挡住排在它后面的普通队列项。

## 等候队列操作 {#the-waiting-room}

### 读取队列 {#read-the-queue}

```http
GET /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/inputs
```

按实际出队读取顺序返回当前等候队列——内核自有回执行排在最前，其后按到达顺序排列——包含每行的文本与 `lock_version`。

只要某一行仍处于 `pending` 或 `blocked` 状态，有权限的成员主体即可对其进行修改：无论是人类成员提交的输入，还是对端 Agent 通过 `send` 发来的输入（`origin: agent`）均如此，因为接收方会话的等候队列归接收方管理。但内核自有行除外：`origin` 为 `task_result` 或 `child` 的行对外部调用者完全不可变，下方所有修改、删除与重排接口遇到它们均会拒绝并返回 `409 kernel_input_immutable`。

停止（Stop）源执行实例会自动撤回其尚未消费的结果回执邮件，并取消已启动但尚未交付的派生补充回复。而已经被合并消费的多 worker 汇总回复则归接收方会话所有，不会因事后单独停止其中某一个源会话而被撤回。单独取消某个子任务只会将该任务的结果改为已取消，若该任务仍欠回执，取消结果依然会正常投递。

### 编辑输入 {#edit-an-input}

```http
PATCH /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/inputs/{public_id}
```

支持编辑输入正文（`text` 或原始 `entries`）及其绑定的附件（`attachments`）、初始模型、`configuration`、`agent_configuration`、`model_selection`、`fallback_models`、`tool_names`（传 `[]` 清空工具；按名传入完整声明列表恢复全部工具）、`steps`（传入数组替换排队中的尾部步骤；省略或传 `null` 保持不变；传 `[]` 清空步骤）、`visible_in_context`、`context_mode`、`history`、`reasoning_replay`，以及 `deliver_at` 或 `deliver_in`。支持传入可选的 `expected_lock_version` 执行乐观锁（CAS）校验，版本不匹配时返回 `stale_object`。

**编辑时的附件处理。** 省略 `attachments` 会保留原有附件绑定：仅传入新 `text` 的编辑会将新文本与该行已绑定的图片重新组合，因此在修复阻塞队首时绝不会意外丢失附件。传 `text: ""` 可清空文字同时保留已绑定附件；传 `attachments: []` 解绑所有附件；传入新 ID 列表则按新顺序重新绑定（若编辑未传 `text` 则保留原文字）。同样绝不能与原始 `entries` 共存。

**组装意图整体替换。** `PATCH` 中只要指定了 `history` 或 `reasoning_replay`，就会用本次传入的对象整体替换原先存储的对应意图；希望保留的子字段必须一并带上。

**定时修改。** 省略时间参数保持原计划不变；传入新时间则重新排期；传入 `deliver_in: "0s"` 使该行立即到期——时间范围上下限与创建时一致。将阻塞的队首重新排期到未来时刻，会立即让排在后面的其他已到期输入先行出队处理，而被改期的输入仍会在新设定的时间准时唤醒。

**编辑阻塞队首即解除阻塞的标准路径**：提交修正后的内容会将该行状态重置回 `pending`，并触发出队调度器重新评估。

`kind`、`role` 以及发送方来源印记在创建时永久冻结，不可修改。

**挂起中的介入指令（held steer）**仅允许执行唯一一种时机晋升编辑：`input: {delivery_mode: "steer_now"}`（可附带 `expected_lock_version`）。该操作会将现有的挂起介入指令原地晋升为立即介入并唤醒目标执行，而不改变其内容或锁定目标。在该行仍处于挂起状态期间重复发送这一晋升请求会被幂等接受；若该行已被消费则返回 `404 not_found`。除这一晋升外夹带任何其他字段均会拒绝并返回 `409 steering_held`。尝试修改普通排队输入的 `delivery_mode` 或将 `steer_now` 降级，会返回指明 `delivery_mode` 的 `422 validation_failed`。对挂起介入指令的其他修改一律拒绝为 `steering_held`；如需取消，直接调用 `DELETE` 即可。

**模型控制项修改**允许省略模型名称引用，例如仅传 `model: {reasoning_enabled: false}`。省略或传 `null` 的子控制项会保留队列中已有的选择；若更换为另一个模型引用，未显式指定的推理控制项则会重置为新模型的默认值。

### 删除输入 {#delete-an-input}

```http
DELETE /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/inputs/{public_id}
```

在输入物化之前将其放弃移除。删除处于 `steering` 状态的输入行即为取消介入指令的标准动作；尚未到期的定时输入同样通过删除来取消。

### 重排队列 {#reorder-the-queue}

```http
POST /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/inputs/reorder
```

传入 `inputs: [public_id, …]` 在成员输入自身的槽位范围内重新调整排队顺序。该列表必须不重不漏地精确包含当前所有非内核排队输入 ID，否则返回 `queue_changed`，防止在调用者不知情的情况下遗漏或错排并发新入队的行。列表中若包含内核输入 ID 则返回 `kernel_input_immutable`，内核回执行的优先位置绝不允许改写。

## 状态码 {#status-codes}

| 状态码 | 错误码 | 说明 |
| --- | --- | --- |
| `200 OK` | — | 成功返回队列列表或编辑后的输入行。 |
| `202 Accepted` | — | 输入已成功受理入队。 |
| `204 No Content` | — | 已成功删除放弃排队输入行。 |
| `400 Bad Request` | `parameter_invalid` | 上传 ID、介入锁定选择器或不带时区的 `deliver_at` 格式非法；`tool_names` 传了标量；同时传入 `slot` 与 `position`；或 `history` 包含未知键或格式错误。 |
| `403 Forbidden` | `not_authorized` | 对当前会话无写权限却尝试提交或编辑输入。 |
| `404 Not Found` | `not_found` | 工作区、会话或输入对调用者不可见，或尝试晋升的介入指令已被消费。 |
| `409 Conflict` | `idempotency_envelope_mismatch` | 同一幂等键被用于内容不同的请求。 |
| `409 Conflict` | `conversation_archived` | 向已归档会话提交新的独立输入；锁定到精确活跃 Run 的介入指令以及已受理执行的回执邮件仍可继续。 |
| `409 Conflict` | `input_queue_full` | 调用者输入队列已达容量上限。 |
| `409 Conflict` | `stale_context`、`stale_timeline` | 新鲜度栅栏校验未通过。 |
| `409 Conflict` | `steering_target_changed` | 锁定的目标 Run 不是当前回复正在运行的候选实例。 |
| `409 Conflict` | `steering_held` | 对挂起中的介入指令尝试执行除晋升 `steer_now` 之外的编辑。 |
| `409 Conflict` | `kernel_input_immutable` | 尝试对 `task_result` 或 `child` 内核行执行编辑、删除或重排。 |
| `409 Conflict` | `queue_changed` | 重排请求未精确列出全部非内核排队输入行。 |
| `409 Conflict` | `stale_object` | `expected_lock_version` 乐观锁版本不匹配。 |
| `413 Payload Too Large` | `content_too_large` | `steps` 规范化 JSON 超过 `1 MiB`。 |
| `422 Unprocessable Content` | `unknown_input_upload` | 未知的、属于其他创建者的或无文件实体的上传 ID。 |
| `422 Unprocessable Content` | `attachments_not_steerable` | 在介入模式下传入了 `attachments`。 |
| `422 Unprocessable Content` | `deliver_at_in_past`、`deliver_at_too_far`、`deliver_at_ambiguous`、`deliver_at_not_steerable` | 定时投递时间超出允许范围、同时指定了两种时间字段，或与介入模式混用。 |
| `422 Unprocessable Content` | `steering_guard_requires_steer` | 传入了 `expected_steering_run_public_id` 但未指定介入投递模式。 |
| `422 Unprocessable Content` | `principal_unknown`、`answerer_not_eligible` | 指定的接收方不存在，或无资格在此会话作答。 |
| `422 Unprocessable Content` | `validation_failed` | 字段超出允许词表或不适用于当前通道：如格式错误的 `agent_configuration`、`model_selection` 或 `fallback_models`，放宽了 `approval_mode`，`tool_names` 超出组装范围，在不支持的类型上传入 `steps`，在非 `assembly` 模式上传入 `variables`，以及 `inline_position_unplaced`、`inline_role_unplaced`、`variable_undeclared` 等（错误消息会指明具体字段）。 |

## 通信字段投影 {#communication-projections}

经由内核 `send` 或 `request` 工具受理的输入会保留 `communication_kind`，并在使用了会话链接时保留 `link_public_id`。严格模式的跨会话通信介入还会在实际生效的 `delivery_mode` 与 `expected_steering_run_public_id` 旁，一并暴露 `requested_delivery_mode`、`on_target_end` 与 `fallback_reason`。这些均是由服务端写入的溯源只读字段，不能在成员创建接口上伪造传入。物化消费后的 Turn 会持续保留通信类型、链接 UUID 与发送方来源印记。

回调结果会准确标识原始的 Input、Turn 与 Variant。正式的 `request` 完成回执邮件还会额外携带 `run_public_id` 与终态 `status`；定时任务（Schedule）回调可能省略这两个字段。在物化之前即被取消的请求会在其完成 Task 的结构化结果中将各执行 UUID 置为 `null`，绝不会凭空伪造出虚拟的 Turn 或 Variant。详见[恢复原始结果](conversation-links.md#recovering-the-original-result)。
