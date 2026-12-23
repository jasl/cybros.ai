---
title: "会话轮次"
description: "读取时间线与单个轮次、追踪特定候选回答、末尾内容写操作（编辑、重新生成、激活）、撤销、停止执行与视图状态管理。"
---

# 会话轮次

轮次（Turn）是会话时间线上的一个位置槽位。每个轮次下方挂载一组候选回答（variants，即候选集 deck），其中处于激活状态（`active`）的候选回答即为会话当前对外展示的内容。所有内容修改操作均只能作用于时间线最末尾（tail）：历史冻结前缀会拒绝修改并返回 `branch_required`；哪怕某个轮次在本地没有后继轮次，只要仍有子分支（descendant）的闭包引用着它，该轮次同样处于冻结保护状态。若需改写中段历史，请从目标轮次创建分支（fork）后在新分支上编辑（见[会话](conversations.md)）。

## 路由 {#routes}

```http
GET    /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/turns
GET    /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/turns/{public_id}
PATCH  /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/turns/{public_id}
DELETE /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/turns/{public_id}
POST   /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/turns/{turn_public_id}/edit
POST   /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/turns/{turn_public_id}/regeneration
GET    /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/regeneration_receipt?idempotency_key={key}
GET    /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/turns/{turn_public_id}/variants
GET    /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/turns/{turn_public_id}/variants/{public_id}
POST   /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/turns/{turn_public_id}/variants/{variant_public_id}/activation
PATCH  /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/turns/{turn_public_id}/variants/{public_id}
GET    /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/inputs/{input_public_id}/materialization
POST   /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/cancellation
```

## 读取时间线 {#read-the-timeline}

### 端点 {#endpoint}

```http
GET /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/turns?limit=&after_position=&before_position=&include_hidden=
```

### 响应 {#response}

返回合并后的时间线，包含继承自父会话的前缀轮次（标记为 `inherited: true`）。每个轮次条目携带其当前激活候选回答的模型身份、预览与渲染正文，并在回复轮次（`direct_reply`）上附带 `prompt_text`——即开启该回复轮次的用户提问原文（种子的可读文本，与封存请求中携带的文字一致）。在 `content` 本身就是用户发言的纯消息轮次（`message`）上，以及仅传图片未带文字的输入种子上，不返回 `prompt_text`。因此客户端单次读取时间线即可同时拿到提问与回答，无需二次查询。

每一个轮次都会明确标明**由谁作答**与**由谁发言**：`answering_user_public_id` 在回复轮次上标识被寻址的回答者，在普通消息轮次或内核摘要轮次上记录会话的默认回答者；`speaker: {user_public_id, handle, kind, display_name}` 在消息轮次上标识发言人，在回复轮次上标识实际产出回复的 Agent 回答者，而在不归属任何成员主体的内核压缩摘要轮次上省略该字段。每一条排队 Input 同样携带接收方与编写者这两个对应字段，因此消费端既能看清当前正在运行的是哪位 Agent 的轮次，也能分辨历史每一轮分别出自哪位 Agent。

由 Run 驱动的候选回答（`source: "run"`）还会附带用于关联事件流的 `run_public_id`，以及 `rounds` 数组：即该 Run 最新的主线模型轮次摘要行（结构同 Run 文本记录行，但省略子工具调用详情，仅含 `task_key`、`status`、`text_preview`、`usage`，以及存在时才出现的压缩截断标记 `compacted_before` 或 `pruned_before`）。时间线轮次只展示线性模型轮次摘要，绝不混入图边、汇合点或主线内部标记。`run_public_id` 与 `rounds` 均为附加可选键，其他来源类型的候选回答不包含它们；当单页携带的 `rounds` 不够用时，请调用该 Run 自有的分页文本记录接口。

由 Run 驱动的候选回答还会附带 `runner_effects`：包含聚合状态 `status` 以及按 Runner 去重记录最早一次已认领写操作的 `runners` 数组。每个条目保留 Runner UUID、源 Run UUID、任务 key 与可选的文件检查点（checkpoint）。缺少检查点证据与“从未触碰过 Runner（`untouched`）”严格区分；执行明细过期清理后该状态变为 `unavailable`。客户端应针对每个记录在案的 Runner 独立评估文件回滚支持情况。

### 隐藏轮次 {#hidden-turns}

默认时间线窗口排除视图状态为 `hidden` 的轮次（而标记为 `excluded_from_context` 的轮次会正常出现在时间线展示中，仅在组装模型上下文时跳过）。显式传入 `include_hidden=true` 可将 `hidden` 轮次一并纳入返回结果（保留其原始 `visibility` 字段并共用同一套位置分页），便于管理界面与故障恢复流程即使在 `active_turn_public_id` 清空后也能定位到处于隐藏挂起状态的执行。

开启该参数依然严格遵守会话访问权限与分支继承视图覆盖规则，已被隐藏抹除（`concealed`）的轮次绝不会返回。该读取开关既不改变提示词上下文组装，也不改变实时文本流推送；客户端在面向用户渲染界面时仍须尊重每个轮次自身的 `visibility` 属性。Ruby SDK 通过 `conversation.turns.list(include_hidden: true)` 暴露该参数。

## 读取单个轮次 {#read-one-turn}

### 端点 {#endpoint-1}

```http
GET /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/turns/{public_id}?include_hidden=
```

### 响应 {#response-1}

以与时间线窗口完全一致的规范投影和有效可见性返回 `{turn: …}`（通过当前分支的视图覆盖表解析可达的继承轮次）。未知的、已隐藏抹除（`concealed`）的或默认处于 `hidden` 状态的轮次返回 `404 not_found`；传入 `include_hidden=true` 会包含 `hidden` 轮次，但绝不包含 `concealed` 轮次。Ruby SDK 将其暴露为 `conversation.turns.fetch(public_id, include_hidden: true)`：只要事先保存了轮次 UUID，断线恢复时一次点查即可到位，无需翻页扫描历史。

已完成候选回答的可展示推理文本可通过独立的[会话已存推理历史接口](conversation-reasoning.md)按模型任务分页读取，不会直接塞入本轮次响应体中。

## 追踪特定候选回答 {#following-one-candidate}

当存在正在等待或正在运行的重新生成候选、且该候选并非当前展示的 `active_variant` 时，单轮点查与时间线窗口读取均会额外返回可选的 `running_variant` 字段。该字段采用完整的候选回答投影结构（其中 `active: false`），包含其独立的 Run UUID 与 `runner_effects`。如果当前正在运行的就是 `active_variant` 本身，则只返回 `active_variant`。正在追踪某次特定受理输入或某次特定重新生成的客户端，必须锁定并比对自己持有的候选回答 UUID，切勿盲目跟随当前正在运行或当前正在展示的任意候选。

由另一候选衍生而来的候选回答还会暴露 `origin_variant_public_id`。内核自动模型回退生成的候选标记 `source: "fallback"`，并通过该字段指向它所接续的原失败候选。追踪某条已受理输入的消费端可以沿着这条精确的自动回退链一路跟进（即便事件已过期清理也不受影响）；而人工编辑与手动重新生成属于全新的独立请求，绝不能用来替换原受理输入的结果。下方的输入物化查询接口始终指向最初生成的原始候选。

无论在时间线、候选集列表还是各内容写操作的响应中，每个候选回答都会固定携带 `memory_context`，记录该次执行启动时捕获冻结的记忆绑定快照（独立于会话当前的 `memory_context` 配置）。该键始终存在：捕获的绑定保留原始 `source`，并附带记录集合 UUID、所有者、作用域与发言人主体的 `capture` 对象；`{"bindings": []}` 表示已禁用记忆；历史记录中若无捕获数据，绝不会回退套用今天的默认配置。普通重新生成会沿用原候选捕获的记忆快照，详见[会话记忆中的捕获与生命周期](conversation-memory.md#captures-and-lifecycle)。

## 读取单个候选回答 {#read-one-candidate}

### 端点 {#endpoint-2}

```http
GET /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/turns/{turn_public_id}/variants/{public_id}
```

### 请求 {#request}

传入预先保存的轮次 UUID 与候选回答 UUID（例如定时任务执行引用或子会话回调源中记录的精确标识）。此端点不设 `include_hidden` 参数。

### 响应 {#response-2}

返回 `{variant: ..., turn: {public_id, inherited}}`。其中 `variant` 采用与候选集列表完全一致的正文、状态、模型、记忆上下文与溯源投影；即便后来激活了其他候选回答，此端点依然精确返回所请求的那一个候选。继承轮次按当前请求会话的有效视图与覆盖状态解析。

在底层 Run 执行明细超过保留期被清理后，可读的候选回答本身依然可用。但 Run 相关字段、`rounds` 与 `runner_effects` 仅在调用者当前仍有权读取源 Run 时才会返回；能够读取候选回答正文并不自动授予源 Run 的执行读取权限。

### 状态码 {#status-codes}

`200` 返回所请求的候选回答。会话不可读、轮次处于 `hidden` 或 `concealed` 状态、候选回答被 `concealed` 或不存在，或候选回答不属于指定的 `turn_public_id` 时，均返回 `404 not_found`。已删除的数据源保持不可用。

## 来源印记与回调溯源 {#source-stamps-and-callback-provenance}

当输入上记录了跨会话来源信息时，`sender_conversation_public_id`、`sender_run_public_id` 与 `sender_task_key` 会作为持久化字段保存在生成的 Turn 上。它们独立于接收方轮次自身的 `run_public_id`，精确指明发送方会话、源执行实例与源任务 key，且在输入出队消费及事件过期清理后依然长期保留，使消费端无需依赖重放事件即可将回调轮次与原始发起任务精确关联。

`input_public_id` 在输入被消费后依然保留最初受理的输入 UUID。子智能体（worker）最终结果回执还会暴露可空的 `callback_result` 对象，包含 `conversation_public_id`、`input_public_id`、`turn_public_id`、`variant_public_id` 与 `requester_speaker_public_id` 五个 UUID 字段，精准锁定独立子会话的正式结果与原始请求发起方，不受子会话后续人工重新生成的影响。原始请求发起方未知时为 `null`（这会阻止跨源批量合并，同时保留精确的子会话结果指针）。以上均为内核写入的只读溯源投影，不可在创建输入时由客户端传入。

物化后的子会话回调轮次还会保留不可变数组 `callback_sources`，每个元素记录对应回调回执的 `input_public_id`、`origin`、`sender_conversation_public_id`、`sender_run_public_id`、`sender_task_key` 以及 `result`（即上文的 `callback_result` 对象）。单条子会话回执包含一个元素；多子会话合并汇总回复包含全部被合并消费的来源且不再设置顶层单数发送方字段，而合并批次中排在前面的纯消息回执轮次各自保留自己的单一来源；普通对话轮次则返回空数组 `[]`。这一设计在不引入额外结果实体、批次组资源或新任务身份的前提下完整记录了多源溯源关系。消费端应遵循目标子会话当前的访问权限规则，通过单候选读取接口读取 `result` 锁定的固定 `variant_public_id`，切勿用该轮次后来切换的其他激活候选替代。

分支（fork）采纳的分界轮次（adopted boundary）属于不经输入消费直接生成的新轮次：它保留既有的分支与源引用字段，不含 `input_public_id`，且 `callback_sources` 为空数组，绝不会伪装成原输入的二次物化。继承前缀中的历史轮次则保留其原始投影字段。

## 恢复已受理输入的物化信息 {#recover-an-accepted-input}

### 端点 {#endpoint-3}

```http
GET /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/inputs/{input_public_id}/materialization?include_hidden=
```

### 响应 {#response-3}

```json
{
  "materialization": {
    "input_public_id": "<accepted input UUID>",
    "turn_public_id": "<original turn UUID>",
    "variant_public_id": "<original candidate UUID>",
    "run_public_id": null
  }
}
```

当原始回复由 Run 驱动时，`run_public_id` 返回对应的 UUID 字符串；对于纯消息轮次、无工具直接推理调用，或原始 Run 已被清理移除的情形，该值为 `null`。该接口直接从保留下来的轮次及其首个候选回答推导原始物化身份，因此无需维护额外的回执表生命周期即可跨越等候队列消费与事件过期长期有效，且绝不会将后续的人工编辑或重新生成候选张冠李戴。

该端点遵循与单轮点查完全一致的会话访问权限、继承可达性、`concealed` 隐藏抹除及 `hidden` 轮次规则。尚在排队等待的输入、已被消费进现有模型轮次的介入指令（steer）、已删除的轮次，或已被 `concealed` 的原始候选均无可读物化记录，统一返回 `404 not_found`。分支采纳的分界轮次没有新的输入身份，而继承前缀中的历史轮次依然正常可读。Ruby SDK 的 `conversation.inputs.materialization(input_public_id)` 在命中时返回该投影，遇到 `404` 返回 `nil`，其余错误正常抛出。此接口专属于会话输入；独立 Run 的输入不存在轮次物化概念。

## 所有内容写操作的统一返回结构 {#the-shape-every-content-verb-answers}

下方所有内容修改操作均以统一的候选回答（variant）结构返回，与候选集列表及时间线分页中的结构完全一致：回复轮次的种子提问文本 `prompt_text` 与附件列表 `attachments` 在存在时一并附带返回。

## 编辑轮次 {#edit}

### 端点 {#endpoint-4}

```http
POST /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/turns/{turn_public_id}/edit
```

### 请求 {#request-1}

传入 `edit: { text }`，或原始模式 `entries`。

### 响应 {#response-4}

提交的内容不会原地覆写旧记录，而是作为一个全新的候选回答（`source: "edit"`）压入候选集并立即设为激活态。该操作对用户消息轮次与助手回复轮次均适用：既可用于修正你自己的提问，也可用于手工覆写助手的回答。在回复轮次上，新生成的编辑候选依然继承该轮次的原始提问种子，因此响应中仍包含 `prompt_text`；在纯消息轮次上则无此字段。

对因底层 Run 挂起（hold）而定稿在失败态的末尾轮次执行手工编辑，代表用户选择直接人工接管给出本轮答案：此后该底层 Run 的所有裁决接口（`retry`、`abandon` 以及修复性步骤追加）均会拒绝并返回 `not_adjudicable`，且该 Run 后续的任何状态变化都不会再翻转覆盖已经人工编辑定稿的轮次。

## 重新生成 {#regenerate}

### 端点 {#endpoint-5}

```http
POST /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/turns/{turn_public_id}/regeneration
```

### 请求 {#request-2}

必须携带 `Idempotency-Key` 请求头；请求体 `regeneration: { model, configuration, agent_configuration, model_selection, fallback_models }` 为可选。嵌套的 `model` 对象可以只传 `reasoning_enabled` 或 `reasoning_effort` 来单独调整当前模型上的推理设置：模型不变时，省略或传 `null` 的子项保留原候选的选择；更换模型时则采用新模型的默认推理设置。

### 响应 {#response-5}

返回 `202`。兼容的封存请求会直接重发以采样生成新的同级候选回答；若调用者指定了新模型则向新模型发起请求。`202` 返回时新候选尚无生成的 `content`，但原轮次的提问种子已克隆到新候选上，因此响应中已携带 `prompt_text`（若存在）。

轮次顶层状态重新变为 `running`，但界面上的旧激活候选会继续保留展示，直至新候选运行完成：若新样本顺利完成，则自动切换激活为新展示的回答；若新样本中途被取消或终态失败，它只会静静留在候选集中，轮次顶层状态恢复为 `completed` 且原回答丝毫未损。若新候选是由 Run 驱动且停在了 `needs_attention` 挂起待处理状态，系统则会激活该失败候选并将轮次标为 `failed`，从而完整保留其人工裁决与同轮重试重开机制。

### 幂等回执 {#the-receipt}

幂等键按“调用者 + 会话 + 重新生成操作”隔离作用域，有效期为 24 小时。使用相同的幂等键和完全一致的参数信封（含目标轮次 ID）重试时，即便新候选早已生成完毕，仍会重放最初的 `202` 响应体并附带响应头 `Idempotency-Replayed: true`。若使用同一幂等键却更改了目标轮次、模型或配置，则返回 `409 idempotency_envelope_mismatch`：如需再次生成另一个新候选，请换用新的幂等键。回执仅保存最初的受理快照，不反映实时运行进度——查询最新状态请读取轮次或对应候选回答。

```http
GET /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/regeneration_receipt?idempotency_key={key}
```

只读查询该调用者保留的重新生成受理回执：存在且可见时返回 `200`，否则返回 `404`。此接口仅做查询，不校验新请求体。若你的应用需要在发起重新生成之前先执行外部环境回滚操作，可先查询此回执避免崩溃重启后重复执行外部副作用，然后再以原幂等键与原请求体 `POST` 完成校验与重放。遇到 `200`/`404` 之外的查询异常时应将结果视为未知。幂等回执保证 Nexus 侧命令原子性，但不会与外部文件系统回滚构成分布式事务。

### 直接重问与重新组装的判定 {#what-is-re-asked-and-what-is-rebuilt}

凡涉及更换模型、关闭推理，或在含原生推理内容上触发了默认推理重放降级，均必须重新组装请求；当前激活候选本身没有封存请求（例如分支采纳的分界轮次或手工编辑轮次）时，同样必须重新组装。

组装模式（`assembled`）提示词在重建时，会先读取严格位于目标轮次下方的当前历史上下文，随后原样铺设目标轮次封存的前导序言（preface，即原请求放在历史之后、提问之前的当轮内联文本，原样照搬绝不重新渲染模板；若原轮次曾依赖历史窗口代携 `lead` 而当前重建窗口已不再包含该前导，则在此自动补铺），最后追加原轮次的原始提问、发言人信封与绑定附件。这样新候选与直接拷贝封存条目的请求一样，完整保留了原请求铺设的前导序言。

原始模式（`raw`）提示词在重建时则严格还原最初提交的消息列表、角色、顺序与上传附件位置，绝不额外拼接历史、模板或发言人信封。输入的 `assembled` / `raw` 模式随提示词跨越重新生成、编辑与分支持久保留，不受档案后续修改 `prompt_mechanism` 的影响。若新选定的目标模型不支持接收 `raw` 请求中的某个原生附件，重新生成会直接报错拒绝，绝不会擅自把 `raw` 原生内容替换成文本占位符。带有生成模型来源标签的原生推理块遵循常规协议兼容规则：可移植摘要文本允许跨模型传递，异构签名与加密块则不会跨模型发送；而 `raw` 调用者自行传入的未打标原生载荷由调用者自行负责兼容性。

### 生成参数配置 {#configuration}

省略 `configuration` 或传 `null` 时，若原候选带有生成参数配置则会予以复用：对于无工具直接推理候选，在同一模型上重新生成会完整继承原请求解析后的全部参数；切换到另一模型时，则**只继承调用者当初显式偏离旧模型目录默认值的参数**，其余参数一律采用新模型的目录默认值。这与内核自动模型回退候选（`fallback`）采用的是完全相同的继承规则——因为如果把旧模型特有的默认参数硬搬过去，一旦新模型的参数词表不同就会无端报错拒绝。

对于由 Run 驱动的候选回答，系统继承其种子任务当初提交的配置，未指定的参数取当前模型目录默认值。显式传入配置对象会整体替换生成参数，传空对象 `{}` 则全部重置为所选模型的当前目录默认值。切换到另一模型时不会跨模型照搬原模型的推理控制项，因此除非请求在 `model` 中显式指定了 `reasoning_enabled` 或 `reasoning_effort`，否则新模型按自身的默认推理开关与强度运行。在接受重新生成前，所选模型会对最终配置（含跨模型继承过来的参数）执行严格校验。

`raw` 模式下的原始 `instructions` 独立于上述生成参数，只要原候选拥有自身执行记录即会保留；而手工编辑候选与分支采纳候选不会从更早的历史执行中翻找旧配置或旧指令。目标轮次此前生成的旧回答正文绝不会混入重新生成的请求中。

### 捕获的执行配置 {#captured-execution-configuration}

省略 `agent_configuration` 或传 `null` 会复用原候选已捕获的配置声明；显式传入对象则在本次新候选中整体替换配置声明（遵循[内联 Agent 配置声明语法](profile-configuration.md#inline-agent-configuration)），它与 `configuration` 中的供应商生成参数彼此独立。

模型不变时，省略 `model_selection` 会保留原候选的模型选择意图；若请求更换了初始模型，省略该字段会为新模型路由生成默认选择意图（如需保留用户的锁定约束，请显式一并传入 `model_selection`）。省略 `fallback_models` 会保留原候选捕获的备选列表（除非同时传入的新 `agent_configuration` 自带了备选列表）；在顶层显式传入数组则会整体替换备选列表（传 `[]` 即禁用自动回退）。以上编写字段均纳入重新生成的幂等信封计算。

### 由 Run 驱动的轮次 {#a-run-backed-turn}

只有 `direct_reply` 类型的轮次支持重新生成；其他类型轮次返回 `unsupported_turn_type`。由 Run 驱动的轮次会重新生成为一个拥有全新独立 Run 的新候选（`source: "run"`，响应携带新的 `run_public_id`）：原 Run 的种子轮次在原 Run 冻结的审批策略下重新发起请求——兼容时直接拷贝封存输入条目，否则按原始 `raw` 或 `assembled` 模式重新组装——而旧候选回答依然完整保留其原有的 Run、模型轮次与展示内容。

重新生成一旦成功受理，会永久停止（Stop）被替换旧候选的未完执行及其尚未投递的衍生工作；重新生成请求若被拒绝，原候选保持毫发无损。重新组装技能目录时固定使用原种子任务冻结的工具集合，即使档案的常驻工具声明此后已发生变更也不受影响。手工编辑候选或分支采纳候选在重新生成时没有历史工具集或技能目录可继承，仅保留原始提问、前导序言与输入模式，不继承旧执行的生成参数或原始指令。在新候选后台运行期间，界面仍展示已完成的旧回答，同时新候选触发的工具审批请求可正常裁决。

当原候选的底层 Run 正处于 `needs_attention` 挂起状态时，重新生成接口会拒绝并返回 `run_needs_attention`：请先对该挂起 Run 完成裁决处理。内核不对原 Run 在外部 Runner 环境上造成的文件改动做主观评判——候选回答上的 `runner_effects` 已如实记录了受影响的 Runner 与检查点，在重新生成前是否先回滚环境完全由调用者决定（例如 SDK 的 `rewind` 组合操作或 `rho` 的 `regenerate` 命令）。

## 激活其他候选回答 {#activate-another-candidate}

### 端点 {#endpoint-6}

```http
POST /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/turns/{turn_public_id}/variants/{variant_public_id}/activation
```

### 响应 {#response-6}

用于切换候选回答：将末尾轮次的当前展示指针拨向另一个已定稿的候选回答。指向尚未定稿的候选返回 `variant_not_active`；对已经是当前激活态的候选重复调用则是零事件、幂等的空操作（no-op）。响应返回目标候选回答自身的投影块（回复轮次上同样包含 `prompt_text`）。选中一个已完成的候选回答会将轮次状态同步置为 `completed`（包括此前选中的是一个失败候选的情形）。

一旦激活切换生效，被替换下来的旧候选名下所有未完成的后台工作以及尚未投递的衍生请求与回执都会被永久停止（Stop）。重新切回某个曾经被取消的旧候选绝不会复活已取消的工作。仅读取单个候选或重复激活当前候选不会触发任何停止副作用。

### 编辑或激活发布的事件 {#what-an-edit-or-activation-narrates}

手工编辑或切换激活候选会在同一个数据库事务中依次写入 `turn_variant` 与 `turn_status` 两条持久化事件，并在事务提交后向实时文本流（transcript feed）推送选定的已定稿轮次快照（见[会话事件与实时流](conversation-feeds.md)）。两条持久化事件均明确标识目标轮次与候选回答；若选中的候选由 Run 驱动，还会附带其 `run_public_id`。`turn_status` 描述的是会话轮次状态，不会篡改底层 Run 自身的状态。消费端可从候选集列表恢复选定正文，并从对应 Run 的追踪接口读取其当前任务与待处理关注项。

## 内核自动回退候选 {#the-kernel-s-own-fallback-candidate}

无工具直接回复可遵循共享的[模型恢复规则](models.md#model-selection-and-recovery)，沿着捕获的有序 `fallback_models` 列表自动推进。遇到模型分类拒答或可重试供应商故障耗尽重试次数后，系统会自动切换到下一个允许的可用候选模型；内核绝不会在此时回头重读档案当前的配置列表。内容安全拦截（content block）或终态客户端请求错误不会触发回退切换。

自动重问会在失败候选旁边新建一个同级候选（`source: "fallback"`），并通过 `origin_variant_public_id` 链接到原失败候选。它保留原始发帖人身份、调用者显式指定的生成参数（未指定的控制项采用新模型默认值），并随身携带已捕获的配置声明、初始模型选择意图与剩余的备选恢复链。

切换期间轮次顶层保持 `running` 状态；失败的旧候选留在候选集中留档，一旦回退候选顺利完成即自动成为当前展示回答。现有的轮次事件会如实上报模型切换详情以及因不可用而被跳过的 `model_skips` 记录。每一条已经尝试过的模型路由都会标记为已消耗（跨后续多次回退或进程重启依然保持已消耗状态）。若所有允许且可用的候选均已耗尽，最终失败状态即告定稿。异构工具历史与附件模态不兼容问题仍按常规校验处理，绝不会为了迁就回退模型而静默篡改用户输入。

内核结果回执邮件由 Run 驱动，统一使用源执行捕获的备选列表，不走独立的当前默认模型回退逻辑。

## 供应商生成错误 {#provider-generation-errors}

供应商在流式或非流式生成中途报错（`finish_quality: error`）会使无工具直接回复候选以 `failure_reason_key: provider_error` 定稿为失败（`failed`）。轮次按常规失败候选规则收敛，若是重新生成失败则不会覆盖原本已完成的旧回答。该次已结束的交互仍会如实记录供应商上报的用量回执，但已产生的半截回复文本、推理片段与工具调用均会被彻底丢弃。此类生成中断错误不会触发自动重试或模型回退；若此前已有公开文本片段推送到实时流，系统会发送带 `reason: failed` 的 `stream_reset` 帧通知客户端撤回清空。

## 撤销末尾轮次 {#undo-the-tail-turn}

### 端点 {#endpoint-7}

```http
DELETE /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/turns/{public_id}
```

### 响应 {#response-7}

返回 `204`。只有位于时间线绝对顶端（apex，即最新一轮）的轮次才会执行物理删除；历史中段的轮次不支持硬删除，必须改用视图隐藏抹除（`concealed`，否则返回 `apex_only`）。物理删除腾出的位置序号永不回填复用。

删除前所有活跃工作必须已终态结束（否则返回 `not_terminal`）。若仍有分支会话（fork）的继承闭包引用着该行，删除会拒绝并在错误消息中指明锁定它的子会话（`descendant_pinned`）。若仍有挂起中的介入指令（held steer）挂载在该轮次上，系统会拒绝删除以防静默丢弃指令（返回 `steering_holds`：请先取消该介入指令，再执行删除）。若某个原始子会话轮次仍欠父会话一份轮次级委托完成报告，删除会返回 `delegation_pending`，直至报告成功转呈落入父会话完成任务为止（而视图隐藏抹除 `concealed` 不会丢弃该原始执行或篡改其报告目标）。底层 Run 仍在存活运行时返回 `run_live`——请先执行停止（Stop）；可删除的轮次会在删除轮次行之前先将其关联的 Run 标记为墓碑。

## 停止会话执行 {#stop-the-conversation}

### 端点 {#endpoint-8}

```http
POST /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/cancellation
```

### 响应 {#response-8}

当成功切断衍生源或取消活跃执行时返回 `202`；当会话中已没有任何可切断的活跃工作或未完回执源时返回 `409 not_running`。该命令一次性停止目标会话内所有的现有执行所有者：包括早期轮次遗留的后台任务、已完成但仍有未消费回执的源执行，以及当前正在运行的回复或重新生成。这一源切断是永久性的；此后用户提交的新输入仍可正常启动新工作，队列中已有的普通用户排队输入也会原样保留。

正在运行的模型调用会终态化为已取消（`canceled`），并由收敛器同步定稿时间线状态。若是重新生成中途被停止，原先已完成的旧回答继续保持激活指针不变。尚未定稿的拒答或过载样本在遇到停止时会直接定稿为失败，不再触发自动模型回退——显式停止优先于自动切换。Run 驱动的运行中回复会排空收敛至 `canceled`；因挂起待处理（hold）而暂停在末尾的底层 Run 同样可通过此接口彻底停止，同时其已定稿的候选回答保持可读。对已经完成的源执行调用停止不会改写其此前已交付的正文或完成状态。

衍生取消会沿着每个子会话请求与补充回复上不可变的发送方 Run 与任务标识递归向下传递：自动移除尚未消费的衍生排队输入，并停止已经启动但尚未交付结果的补充回复（含其后台工作）。但已被合并消费的多子会话汇总回复除外：该汇总回复的所有权已归属接收方会话，只有对接收方会话自身调用停止才会取消它。同一个可复用的子智能体会话中后来收到的其他独立请求，绝不会仅仅因为“该房间最初是由一个现已停止的旧 Run 派生的”而被无辜连坐取消。对子会话调用停止绝不会反向停止其父会话。

调用此接口要求对目标会话具备 `full` 完整权限；递归取消其衍生工作时既不会重新拿子会话的访问列表拦截调用者，也不会向调用者泄露子会话的任何正文内容。对回收站（已归档）中的会话同样允许执行停止。此前已经公开发布的回复以及外部工具已经产生的物理副作用不会被回滚撤销。

## 视图状态 {#view-state}

### 端点 {#endpoint-9}

```http
PATCH /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/turns/{public_id}
```

### 请求 {#request-3}

传入 `turn: { visibility?, concealed? }`。

### 响应 {#response-9}

这是横跨分支（fork）分界线两侧的统一视图状态写入口：对于当前会话本地产生的轮次直接更新轮次行自身列；对于继承自父会话的前缀历史行，则在当前子会话自己的覆盖表（override）中写入视图状态——底层的共享历史行丝毫不受触碰，任何其他兄弟或后代分支也完全不受影响。

仅限末尾操作的约束配有明确的专属错误码：未被任何子分支锁定的绝对顶端轮次不允许隐藏抹除，应直接硬删除（否则返回 `apex_never_conceals`）；只有已达终态的行才允许隐藏抹除（否则返回 `not_terminal`）；取消抹除恢复显示时，只有恢复后该行恰好重新成为有效时间线末尾时才允许执行（否则返回 `branch_required`；连续隐藏抹除的多轮须自底向上逐轮恢复）。

## 候选集（Deck） {#the-deck}

```http
GET   /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/turns/{turn_public_id}/variants
PATCH /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/turns/{turn_public_id}/variants/{public_id}
```

列表接口读取某个可达轮次下所有未抹除的候选回答并标明 `active` 布尔位，每一项均采用与时间线分页完全一致的候选回答块结构（存在时附带回复轮次的种子文本 `prompt_text` 与 `attachments`）。

`PATCH …/variants/{public_id}` 接收 `variant: { concealed: }`，用于隐藏抹除或恢复本地轮次下的某个候选回答。当前正处于激活态的候选不允许直接抹除（返回 `variant_active`：请先激活另一个候选）；若抹除后腾出的槽位已被新候选占用，尝试恢复时会如实返回 `slot_occupied`。

## 状态码 {#status-codes-1}

| 状态码 | 错误码 | 说明 |
| --- | --- | --- |
| `200 OK` | — | 成功返回时间线、单个轮次、候选集列表、内容写操作生成的候选，或保留的重新生成幂等回执。 |
| `202 Accepted` | — | 重新生成请求或停止取消请求已被受理。 |
| `204 No Content` | — | 末尾轮次已被物理删除。 |
| `403 Forbidden` | `not_authorized` | 无写权限发起修改，或无 `full` 完整权限发起停止取消。 |
| `404 Not Found` | `not_found` | 未知的、已隐藏抹除（`concealed`）的或默认隐藏（`hidden`）的轮次、不可读的物化信息，或指定幂等键无可见保留回执。 |
| `409 Conflict` | `branch_required` | 修改目标不在时间线末尾，或恢复被抹除轮次后该轮次不会落在时间线末尾。 |
| `409 Conflict` | `apex_only` | 尝试物理删除历史中段的轮次；请改用 `concealed` 隐藏抹除。 |
| `409 Conflict` | `apex_never_conceals` | 尝试对未被任何子分支锁定的绝对顶端轮次执行隐藏抹除（应直接物理删除）。 |
| `409 Conflict` | `not_terminal` | 目标轮次仍有未完结的活跃工作，或尝试抹除非终态行。 |
| `409 Conflict` | `run_live` | 目标轮次关联的底层 Run 仍在运行；请先停止执行。 |
| `409 Conflict` | `descendant_pinned` | 仍有分支会话引用该轮次；错误消息会指明锁定它的会话。 |
| `409 Conflict` | `steering_holds` | 仍有挂起中的介入指令指向该轮次；请先取消介入指令。 |
| `409 Conflict` | `delegation_pending` | 原始子会话轮次仍欠父会话一份轮次级委托完成报告。 |
| `409 Conflict` | `run_needs_attention` | 原候选的底层 Run 处于挂起待处理状态；请先完成裁决。 |
| `409 Conflict` | `variant_not_active` | 请求激活的目标候选尚未定稿结算。 |
| `409 Conflict` | `variant_active` | 尝试隐藏抹除当前正处于激活态的候选；请先激活其他候选。 |
| `409 Conflict` | `slot_occupied` | 尝试恢复的候选其原释放槽位已被占用。 |
| `409 Conflict` | `unsupported_turn_type` | 尝试对非 `direct_reply` 类型的轮次执行重新生成。 |
| `409 Conflict` | `idempotency_envelope_mismatch` | 同一幂等键被用于不同的目标轮次、模型或配置参数。 |
| `409 Conflict` | `conversation_archived` | 尝试对已归档会话执行内容修改操作。 |
| `409 Conflict` | `not_running` | 调用取消停止时已没有任何可切断的活跃执行或未完回执源。 |
| `422 Unprocessable Content` | `validation_failed` | 请求体格式错误，或所选模型拒绝传入的生成参数配置。 |
| `422 Unprocessable Content` | `agent_configuration_invalid`、`model_selection_invalid`、`fallback_models_invalid` | 重新生成传入的 Agent 配置声明、模型选择意图或有序备选模型列表不符合语法规范。 |

编写请求时同样支持传入 `executor_contexts`；其数据结构与继承规则详见[捕获的执行器上下文](run-steps.md#captured-executor-context)。
