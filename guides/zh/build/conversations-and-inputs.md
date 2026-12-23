# 会话与输入机制

会话（Conversation）在所属工作区（Workspace）下承载输入队列、轮次、候选回答、历史分支、记忆绑定与访问控制规则。输入（Input）是进入会话的唯一正门：无论是用户消息、运行中介入指令（steer）、内核回执还是定时任务指令，全都作为 Input 进入会话，并由内核统一物化（materialize）为轮次。

## 路由 {#routes}

```http
GET    /agent_api/v1/conversations
GET    /agent_api/v1/workspaces/{workspace_id}/conversations
GET    /agent_api/v1/workspaces/{workspace_id}/conversations/archived
GET    /agent_api/v1/workspaces/{workspace_id}/conversation_search
POST   /agent_api/v1/workspaces/{workspace_id}/conversations
GET    …/conversations/{conversation_id}
GET    …/conversations/{conversation_id}/export
GET    …/conversations/{conversation_id}/history
GET    …/conversations/{conversation_id}/children
PATCH  …/conversations/{conversation_id}
DELETE …/conversations/{conversation_id}
POST   …/conversations/{conversation_id}/archive
POST   …/conversations/{conversation_id}/unarchive
POST   …/conversations/{conversation_id}/takeover
GET    …/conversations/{conversation_id}/links
POST   …/conversations/{conversation_id}/links
GET    …/conversations/{conversation_id}/links/{link_id}
POST   …/conversations/{conversation_id}/links/{link_id}/closure
GET    …/conversations/{conversation_id}/inputs
POST   …/conversations/{conversation_id}/inputs
PATCH  …/conversations/{conversation_id}/inputs/{input_id}
DELETE …/conversations/{conversation_id}/inputs/{input_id}
POST   …/conversations/{conversation_id}/inputs/reorder
GET    …/conversations/{conversation_id}/inputs/{input_id}/materialization
POST   …/conversations/{conversation_id}/forks
PUT    …/conversations/{conversation_id}/default_runner
PUT    …/conversations/{conversation_id}/access
POST   …/conversations/{conversation_id}/cancellation
GET    …/conversations/{conversation_id}/turns
GET    …/conversations/{conversation_id}/turns/{turn_id}
PATCH  …/conversations/{conversation_id}/turns/{turn_id}
DELETE …/conversations/{conversation_id}/turns/{turn_id}
POST   …/conversations/{conversation_id}/turns/{turn_id}/edit
POST   …/conversations/{conversation_id}/turns/{turn_id}/regeneration
GET    …/conversations/{conversation_id}/turns/{turn_id}/variants
POST   …/conversations/{conversation_id}/turns/{turn_id}/variants/{variant_id}/activation
PATCH  …/conversations/{conversation_id}/turns/{turn_id}/variants/{variant_id}
GET    …/conversations/{conversation_id}/turns/{turn_id}/variants/{variant_id}/request
POST   …/conversations/{conversation_id}/context_estimate
POST   …/conversations/{conversation_id}/compaction
GET    …/conversations/{conversation_id}/events
GET    …/conversations/{conversation_id}/memory
POST   …/conversations/{conversation_id}/memory
POST   …/conversations/{conversation_id}/memory/show
POST   …/conversations/{conversation_id}/memory/delete
WS     /agent_api/v1/cable
```

创建操作要求提供 `Idempotency-Key` 请求头；回执在 24 小时内重放原始状态码与响应体，并附带 `Idempotency-Replayed` 标记。

如需重命名会话、替换会话元数据或修改单会话成本上限，请先读取会话并在提交变更字段时携带当前的 `lock_version`。若期间已有更新写入，接口将返回 `409 stale_object` 并保留较新的值；请重新拉取并合并变更后再重试，详见[更新会话](../reference/agent-api/conversations.md#update-a-conversation)。

## 输入字段 {#inputs}

| 字段 | 取值与说明 |
| --- | --- |
| `kind` | `direct_reply` 启动模型回复；`message` 仅记录发言而不触发回复 |
| `role` | 默认为 `user` |
| `text`、`attachments` | 消息正文与已暂存的上传文件；模型支持原生多模态时，图片与 PDF 会直接以内生块传入 |
| `delivery_mode` | `queue`（默认）等待当前轮次边界；`steer` 在运行中工作的下一个模型边界注入，若目标工作已结束则回退为普通排队；`steer_now` 在长耗时工具继续运行的同时立即在待处理工具前插入一个模型边界 |
| `expected_steering_run_public_id` | 仅当指定的 Run 仍在运行时才应用本次介入指令 |
| `model` | `{ "model": "provider/model", "reasoning_enabled": …, "reasoning_effort": … }` |
| `model_selection`、`fallback_models` | 结构化的模型选择约束条件与有序故障回退列表覆盖项 |
| `agent_configuration` | 为本次执行单独冻结的可选完整无身份配置声明 |
| `deliver_at`、`deliver_in` | 将排队输入延迟至指定时间再投递；使用绝对时间可保证幂等重放精确一致 |
| `tool_names`、`approval_mode`、`configuration` | 为本次请求收窄已声明工具集或收紧审批模式；绝不允许放宽权限 |
| `steps` | 追加在首个模型任务之后的客户端编排 DAG 步骤；详见[DAG 与代码编排](orchestration.md) |
| `answering_user_public_id` | 在群组会话中通过公开 UUID 或 `@handle` 指定另一位回答者（Ruby SDK 中支持别名 `to:`） |
| `speaker_public_id` | 将输入归属到已注册的外部渠道发言人（ingress speaker） |
| `context_mode: "raw"` | 在 `raw` 提示词机制下由调用方直接提供完整模型请求 |

返回 `202` 代表输入已被受理。读取 `inputs/{id}/materialization` 可找回该输入生成的轮次（turn）、候选变体（variant）以及可空的 Run；该映射在输入被消费以及事件超出保留期后依然持久保留。处于 `blocked` 状态的输入带有 `blocked_reason`，请携带 `expected_lock_version` 通过 `PATCH` 修改或直接将其删除，切勿重复提交。

内核来源（kernel-origin）的输入——后台任务结果、子会话回复、定时任务报告——优先级高于普通排队输入，会先行出队消费。当 `wake: "auto"` 时，它们会在会话空闲时自动触发新一轮模型回复；当 `wake: "passive"` 时，它们仅物化为一条纯消息轮次，留待下一次主动输入一并读取。

## 轮次与候选变体 {#turns-and-variants}

一个轮次（Turn）对应时间线上的一个槽位。回复轮次的 `active_variant` 是当前展示的回答，`running_variant` 则是正在进行的重新生成。调用 `…/regeneration` 会创建新的候选变体与新的 Run，并永久停止被替换候选变体尚未完成的工作；调用 `…/variants/{id}/activation` 切换激活其他候选变体时，同样会永久取消被替换变体的未完工作。`…/edit` 可在不调用模型的情况下直接创建手工编辑变体。你也可以删除轮次，或通过 `…/cancellation` 停止会话当前的执行；已发布的内容仍然可读。

轮次列表按位置窗口分页；已知轮次可直接按 ID 读取。即使流式推送的草稿看起来已经完整，落定后的权威文本仍应从轮次资源上读取。

## 会话生命周期 {#lifecycle}

会话包含活跃工作列表、归档（可恢复）与删除（在所有接口表面彻底隐身的墓碑状态）。归档与删除均会发布 `conversation_ended` 事件。归档会关闭新的独立输入准入，但已受理的执行及其结果投递仍会继续完成；删除墓碑则会终止事件流。对派生子会话拥有完整权限（full standing）的人类成员还可以调用 `POST …/takeover`，在不中断运行中工作的前提下将该子会话及其子树原地脱离父会话的生命周期管辖（发布 `conversation_taken_over` 事件）。会话访问级别详见[工作区与权限控制](../operate/workspaces-and-access.md)；`PUT …/access` 整包替换权限载体。

## 分支与侧边会话 {#forks-and-sides}

`POST …/forks` 在指定轮次处分叉历史并创建新会话，同时复制当时的访问控制行并将源会话的派生完整权限主体具象化写入。**侧边会话（side conversation）** 是一种用于临时分支的 fork 模式，其引用的历史快照仅作为只读上下文，不会改写原会话或产生回流回复。分叉点之前的各 Runner 副作用会被一并投影出来，便于客户端独立恢复每台 Runner 的检查点。

## 上下文压缩与估算 {#compaction-and-context}

当上下文超出模型窗口时，Nexus 会自动执行修复而非直接报错退出：根据配置的 `compaction_policy` 选择内核摘要器、委托的自定义摘要工具或旧工具结果剪枝。轮次中途触发的压缩与轮次间隙生成的摘要均会发布 `context_compacted` 事件。上下文估算接口与带 `render: true` 的预览功能可在实际发送前查看提示词组装结果。

## 记忆与历史检索 {#memory-and-history}

会话所绑定作用域内的记忆文档由默认提示词机制自动注入，并通过内核工具读写；详见[记忆集合、KV 存储与上传](memory-store-and-uploads.md)。较早的上下文可通过关键词搜索与有界历史读取工具按需查阅，而执行明细的保留时长则由账户的[保留策略](../operate/retention-usage-budgets.md)决定。

关于字段定义表、响应结构、生命周期、访问控制、记忆绑定、上下文压缩、事件流与状态码的完整规范，请参阅[会话参考文档](../reference/agent-api/conversations.md)，以及配套的[历史搜索与进度](../reference/agent-api/conversation-history.md)、[推理历史重放](../reference/agent-api/conversation-reasoning.md)和[执行明细保留期](../reference/agent-api/execution-retention.md)。

## 双向协作与原始结果恢复 {#bidirectional-work-and-original-results}

向已有会话指派任务并跟踪结果时请使用 `request`，并妥善保存受理回执中的 Input UUID 与完成任务（completion Task）地址；发送无需回执的普通消息则使用 `send`。在原始 `request` 尚未结案期间，协作方可以通过[会话通信链接（Conversation link）](../reference/agent-api/conversation-links.md)反向提问；针对该追问的往返回复不会替换原始请求，也不会提前满足原始请求的完成条件。

例如，请求方以 `lifetime: "conversation"` 发送 “Review this patch”，执行方通过会话链接追问 “Which runtime?”，随后请求方通过链接回复 “Ruby”。此时调用方依然通过读取最初评审请求返回的那个 completion Task 来获取最终评审结果。如果调用方需要打断某个正在运行的特定模型边界，可携带精确的 `expected_steering_run_public_id` 以及 `on_target_end: "fail"` 或 `"queue"` 发送 `delivery_mode: "steer_now"`；当目标已结束而回退为排队时，系统会保留原始 Input UUID 并记录 `fallback_reason`。

有界等待（await）超时仅结束当次等待，请求本身仍在继续运行。恢复时请读取原始 completion Task 或使用已受理 Input 的执行跟踪辅助器，绝不要拿目标会话最新的 Turn 或手动重新生成的活跃候选回答顶替。仅凭尚未生成 materialization 这一现象无法判断最终结果，在权威证据出现前应将结果视为未知。关闭会话链接会切断后续新消息并清理尚未消费的关联消息，但不会取消接收方已开始消费的工作或独立的 `request`。关于取消归属规则请参阅 [Run 编排工具参考](../reference/agent-api/run-orchestration.md)，三语言调用方式请参阅 [SDK 绑定示例](../reference/agent-api/conversation-links.md#sdk-bindings)。
