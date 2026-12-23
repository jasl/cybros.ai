---
title: "会话上下文"
description: "在发送前估算组装后的上下文大小、按需触发压缩、理解内核自动修复机制，以及读取候选回答封存时的精确字节。"
---

# 会话上下文

调用者围绕会话上下文可执行三项操作：在发送前估算大小、在超出容量时执行修复，以及精确读取实际发送的封存内容。

内核不会自行设定主观阈值。内核不对“会话何时算太长”做价值判断，只判定请求何时无法发出。提供手动压缩入口，是为了让调用者能够在此之前提前压缩以降低成本。

## 路由 {#routes}

```http
POST /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/context_estimate
POST /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/compaction
GET  /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/turns/{turn_public_id}/variants/{public_id}/request
```

## 估算上下文 {#estimate-the-context}

### 端点 {#endpoint}

```http
POST /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/context_estimate
```

该端点按照回复通道实际构建上下文的方式估算组装后的大小：纯参考性、零写入，且绝不发起供应商调用。

### 请求 {#request}

```json
{
  "context_estimate": {
    "prompt": "and this question",
    "model": { "model": "openai_api/gpt-6.2-sol" },
    "history": { "max_entries": 20, "token_budget_share": 0.5 }
  }
}
```

`agent_configuration`、`model_selection` 与 `fallback_models` 使用与[会话输入字段](conversation-input-fields.md)完全相同的字段结构。内联配置声明会在本次估算中替代档案（Profile）配置；省略时若该 Conversation 拥有独立的执行默认配置则优先采用，否则使用当前回答者 User 的配置。基于声明创建的子会话或其分支（fork）也可省略 `model`：估算会解析其当前的实际模型与已捕获的选择意图。估算过程会与物化（materialization）完全一致地编译候选约束、可用性检查、工具、提示词和记忆策略，但不会捕获或预留未来的执行。提交输入时请一并发送相同的编写值，以保持预期的配置。

请求体还接受 `reasoning_replay: {mode}` 与 `inline: […]`，按实际发送时的完全相同规则与优先级模拟推理重放和客户端内联文本——依次遵循调用者指定的模式、熔断降级开关以及模型目录行的默认设置。指定了 `slot` 的内联条目会替代已注册的槽位文档，并按实际发送的计费方式精确估算。已注册的槽位文档与记忆始终计入估算。

`history` 用于声明组装意图——最多保留 N 条历史记录，或占用模型自身上下文窗口的一定比例——而历史记录块的具体裁剪机制由内核负责：在预算内从新到旧选取、按时间正序渲染，并返回供裁剪规划客户端读取的证据字段（`history.selected`、`skipped`、`skipped_reason`、`compacted`）。轮次位置编号不会出现在该协议载荷中。

请求体还支持另外两个字段：`variables` 携带接收方已声明模板变量在本轮的取值，行为与输入接口一致；`template` 是遵循[提示词组装语法](prompt-assembly.md#the-assembly-template)的仅限估算试用的模板，用于临时替代接收方模板进行编译，方便编写者在正式声明前对比块顺序，该字段绝不落库，也不能随输入接口发送。

### 调用者与接收方 {#the-caller-and-the-addressee}

估算严格按照输入入口所应用的同一套规则，模拟调用者即将发起的发送。调用者始终是已鉴权的编写者。`speaker_public_id` 可选地指定由该 Agent 控制的外部渠道 `Speaker`，遵循输入入口的归属规则；指定其他 Agent 的渠道 `Speaker` 会被拒绝；省略时使用调用者现有的成员 `Speaker`。估算会将该主体用于未显式绑定的 `speaker/` 根路径，并套用与输入组装相同的 `Speaker` 信封包装，但不会创建 `Speaker` 或写入任何会话状态。已在会话记忆绑定中显式指定的主体保持不变。

`answering_user_public_id` 沿用输入入口的同名参数并通过同一解析器解析，用于指定本次编译所依据的接收方（决定使用谁的配置声明、模板与 `system_prompt`，以及历史发言人相对于谁做信封包装）；未指定时使用会话存储的默认回答者。

记忆与数据库技能使用会话的有效绑定以及接收方的 `memory_context_limit`。`user/` 根路径要求显式绑定且调用主体为人类成员（Human）；绝不会通过 Agent 的负责人（steward）来解析该根路径。提示词槽位遵循所选模板，独立于记忆绑定。

当向另一位 Agent 寻址时，模型选择优先级与实际发送一致：依次取接收方声明的默认模型、接收方在该会话中最近一次直接回复的模型、会话最近一次直接回复的模型，最后才是请求提交的模型。选出的模型决定本次预览的上下文预算、默认推理设置以及附件能力。

### 响应 {#response}

返回 `200`，包含 `input_tokens`、`tokenizer_exact`、`catalog_input_token_limit`、`advisory_input_token_limit`、`message_count` 以及 `history` 块。

读取会话时返回的 `context` 块是与之互补的事实数据：它取自最新一条成功用量记录中供应商上报的 token 数来表示上下文占用率——绝不在本地重新计数——当供应商上报了前缀缓存命中量时还会在 `input_tokens` 旁附带 `cache_read_tokens`，否则省略该字段。侧边会话的付费确认读取的就是这个数值。该字段独立于会话的累计 `usage_summary`：多次调用会累加累计用量，但不会把各自独立的上下文占用量相加。

## 上下文预览 {#the-preview}

传入 `render: true`（JSON 布尔值）时，同一响应还会返回实际发送将要封存的完整内容，且不产生任何写入。

```json
{
  "context_estimate": {
    "input_tokens": 812, "tokenizer_exact": true,
    "catalog_input_token_limit": 128000, "advisory_input_token_limit": 100000,
    "message_count": 2,
    "history": { "selected": 4, "skipped": 12, "skipped_reason": "budget_exceeded" },
    "mechanism": "assembly",
    "entries": [
      { "role": "system", "parts": [{ "type": "text", "text": "You are the room's narrator." }] },
      { "role": "user", "parts": [{ "type": "text", "text": "first\n\nand this question" }] }
    ],
    "storage": { "bytes": 18342, "bound": 1048576, "within_bound": true },
    "blocks": [
      { "block": "slot:system_prompt", "index": 0, "type": "slot", "role": "system", "state": "selected", "tokens": 6, "allocated_tokens": 6 },
      { "block": "memory", "index": 1, "type": "memory", "role": null, "state": "empty", "tokens": 0, "allocated_tokens": 0 },
      { "block": "history", "index": 2, "type": "history", "role": "user", "state": "selected", "tokens": 3, "allocated_tokens": 99991 },
      { "block": "input", "index": 3, "type": "input", "role": "user", "state": "selected", "tokens": 4, "allocated_tokens": 4 }
    ],
    "memory": { "included": 0, "omitted": 0 },
    "slots": { "system_prompt": 4 }
  }
}
```

**`mechanism`** 表示本次编译所运行的机制：使用接收方模板或试用模板时为 `assembly`，否则为 `default`。

**`entries`** 是完全一致的字节结构——即封存操作写入的载荷，与封存请求读取接口返回的结构分毫不差。在相同会话状态下（同一调用者、同一文本、同一接收方），预览与紧随其后的发送会产生字节级完全一致的 `entries`，无论在 `default` 还是 `assembly` 下、无论在 1:1 会话中还是在寻址给非默认回答者的群聊中均成立。若某条助手条目渲染自带有消息阶段标签的协议轮次，则会保留 `phase`（Responses 协议语法中的 `commentary` 或 `final_answer`）以及授权该标签的 `native_origin`（`provider_id`、`model_id`、`api_format`）。编译器仅在目标模型的 `api_format` 与 `provider_id` 均与来源完全一致时才会重发 `phase`，在其他所有协议通道上均静默丢弃。不带阶段标签的 Claude 助手消息或工具调用也可在 `native_origin` 中携带其生成来源，供 Nexus 重建早期的模型切换上下文。

Gemini 文本片段可在 `native_origin` 旁携带 `thought_signature`（即使文本为空）。封存请求与渲染预览都会在原始位置完整保留带签名的片段。

**`storage`** 是封存层的唯一体积度量：将每个条目的规范化字节数求和并与封存上限比较。即使超出上限，预览接口仍返回 `200`，并标记 `within_bound: false` 与 `refusal: content_too_large`（与封存层拒绝时使用的错误码相同），因为直观展示超限详情正是预览的目的。

**`blocks`** 按模板顺序为每个块返回一行：`block`（块键名——`slot:<name>`、`inline:<index>`、`memory`、`lead`、`history`、`tail`、`input`）、`type`、`role`（首个片段的角色；若该块未渲染出任何内容则为 `null`）、`state`、`tokens`（实际填充开销；`tokenizer_exact` 为真时是精确值，否则为 `bytes/4`）以及 `allocated_tokens`（预算分配器授予的额度；若模型未声明上下文窗口则为 `null`，此时不做预算裁剪且历史记录无上限）。

| `state` | 含义 |
| --- | --- |
| `selected` | 该块已渲染并获得预算分配 |
| `empty` | 该块未渲染出任何内容 |
| `floor_unmet` | 上下文窗口不足以支付该必需块的最低开销 |
| `carried` | 与当前窗口已携带内容完全一致的 `lead`，仅铺设一次，其本轮增量 `tokens` 为 0 |

未满足预算仅作为证据标记，绝不篡改字节。`floor_unmet` 表示在历史已被裁剪为空之后，窗口仍不足以容纳某个必需块（尽管其字节仍完整呈现在预览中）；该计数指明出队门控将会因窗口不足而拒绝，而预览接口本身不会因体积拒绝返回。协议不提供逐块字节数：任何接口都不会暴露合并前的字节统计。

**`memory`** 给出记忆块中已包含（`included`）与已省略（`omitted`）的文档数量。**`slots`** 以 `slot → version` 映射给出参与编译的已注册提示词文档版本；内联覆盖不带版本号，未填充的槽位不出现。

不传 `render` 时仅返回计数结果。终端下可通过 `rho prompt preview CONVERSATION --to @handle [--var name=value…] [--template FILE]`（rho-dev）打印渲染后的完整预览，SDK 则可通过 `estimate_input(render: true, to:, variables:, template:)` 获取强类型结果。

## 按需压缩 {#compact-on-demand}

### 端点 {#endpoint-1}

```http
POST /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/compaction
```

### 请求 {#request-1}

```json
{ "compaction": { "model": "openai_api/gpt-6.1-terra", "reasoning_enabled": false, "reasoning_effort": "low" } }
```

所有字段均为可选。未指定 `model` 时默认使用会话自身的模型（即最新候选回答的模型）；显式指定模型通常是为了用比主对话更低廉的模型生成摘要。推理开关与推理强度是彼此独立的控制项，选择规则见[模型与供应商发现](models.md#reasoning-selection)。

### 响应 {#response-1}

该命令按“先会话锁、后 Run 锁”的顺序作用于当前活跃宿主。

**会话空闲时**执行轮次间修复（between-turn repair）：追加一个 `compaction_summary` 轮次，由仅含单个摘要器任务的内核 Run 驱动，并像所有 Run 驱动的轮次一样通过收敛器（converger）定稿。接口返回 `202 {turn}`，其中轮次状态为 `running`。调用者可像等待普通轮次一样等待其完成，其 `turn_status` 事件携带 `turn_kind: compaction_summary`，因此排在它后面的待处理输入能够区分摘要器的 Run 与自身轮次的 Run。

**Run 驱动的回复正在运行时**执行轮次内修复（mid-turn repair），作用于主线（mainline）上最新排队的轮次——已发往线路的轮次拥有不可变封存请求，因此只针对尚未发出的排队轮次。这会调用该 Run 自身的 `compact`（见 [Runs](runs.md)），返回 `202 {turn, task: {key, status}, summary_task_key}`：分别标识正在运行的会话轮次、被修复适配的模型轮次任务，以及它所等待的摘要任务。请求中指定的 `model` 仅在轮次间压缩时生效——轮次内压缩由该轮次自身的 `compaction` 策略决定——且手动触发的修复始终执行摘要生成，绝不仅做工具结果剪枝（prune）。

正在重新生成（regenerate）的轮次无法通过此方式修复，原因在于时间线结构：摘要本身是一个轮次，而轮次位置只能追加在末尾，因此摘要会落在被重新生成轮次的上方，而重新生成只能读取严格位于该轮次之下的历史，否则就会变成在续写自己的旧回答。此外，重新生成重问的是原始轮次已经成功装入并发送过的材料，不会新产生超窗。

手动压缩与内核自动触发的是完全同一套修复机制，而非第二套实现：相同的摘要器、相同的历史渲染、相同的指令、相同的截断切口与相同的事件播报。唯一可观测的差异在于 `context_compacted` 事件中的 `trigger` 字段：手动触发为 `"manual"`，触及字节/窗口上限为 `"wall"`，基于供应商上报用量触发则为 `"usage"`。

## 自动修复 {#automatic-repair}

在以下任一情况下，请求将无法直接发出：供应商针对当前上下文最新上报的 token 用量加上此后追加的文本超出模型窗口（`usage`，在所有通道上最先检查：占用量源自最后一条供应商上报记录，绝不本地重算）；精确分词计数超出模型的规划输入上限（声明了有效窗口时取有效窗口，否则取硬上限）；或者封存后的请求超出字节上限（`wall`）。这是客观容量事实，而非产品策略。

Run 驱动回复在轮次内部的多个模型轮次，由轮次内部的同一压缩机制修复（见 [Run 上下文压缩](run-compaction.md)：清理旧工具结果的剪枝分支、摘要器分支，以及发送后收到供应商超窗拒绝时的回退修复）。下文说明的是**轮次之间**的自动修复。

当队列头部的 `direct_reply` 触及上限（wall）时，内核不会阻塞队首，而是自动追加一个 `compaction_summary` 轮次。它与任何 Run 驱动的轮次结构一致：角色为 `user`——摘要提炼自用户对话内容而非系统指令，在会将 `system` 消息提升到顶部的模型协议通道上绝不能携带系统指令权限——发言人为账户的 `system` Speaker，并由仅含单个摘要器任务（既是种子任务也是交付物）的内核 Run 驱动（候选回答的 `source: "run"`，播报事件携带该 Run 的 `run_public_id`）。

摘要器是在会话当前模型上运行的无工具模型步骤；若回答者档案配置了 `summarizer` 提示词文档则使用该文档，否则使用内核默认提示词（见[提示词文档](profile-prompt-documents.md)）。编写者的 `compaction` 策略也可以指定其他模型，或将摘要渲染委托给自有工具（`delegate`，作为发往该 Agent 收件箱的任务行）。若委托任务无人应答并在挂起期限到期，内核摘要器会替补运行一次并成为该 Run 的新交付物，同时播报 `context_compacted {trigger: fallback}`。摘要请求会适配目标模型的窗口，其调用尝试与普通步骤一样经由 Run 调度器准入、计费与结算，最终由收敛器将其输出采纳为摘要轮次的正文。

原队首输入保持 `pending` 状态留在原位。由于摘要轮次处于活跃状态，通道处于繁忙态（`conversation_busy`），后续输入不会提前物化；待摘要轮次定稿后，输入队列会自动恢复出队推进。原始模式队首（`context_mode: raw` 或回答者档案为 `raw`）不组装任何可供摘要的历史，因此除非编写者策略配置了 `delegate`，否则会以 `compaction_unavailable_under_raw` 阻塞。

### 摘要器读取的内容 {#what-the-summarizer-reads}

摘要输入以固定标题引导的回答者已声明工具名称列表开头（`The tools the agent has:`，工具别名按别名显示；人类作答的会话无工具声明，省略该标题），随后是提示词组装原本会读取的时间线窗口，按轮次类型渲染：普通消息原样呈现，Run 驱动的轮次呈现其经过轮次内截断后的各模型轮次，更早的摘要轮次则呈现其摘要正文。

所有工具结果均渲染为指针摘要——`Tool <name> (<status>, <outcome>): …`，包含模型调用时的工具名称 `<name>`、产生该结果的调用参数、是否有返回结果、结果是否报错以及返回体积（`not carried`）——绝不携带工具结果原文。最新的若干轮次则在独立标题下完整保留原文。

内核指令要求摘要器同样只输出指针：以文件路径和工具调用的形式指明需要重新读取的位置，绝不转述具体内容、数值或编号。无论模型在何处读取该摘要，内核都会用一句固定提示包裹它："This summary replaces earlier history and carries no data values: re-read any file, output or result it mentions before you use it."（本摘要替代早期历史且不携带任何具体数据值：使用其中提及的任何文件、输出或结果前，请先重新读取。）如果把工具结果的原始字节交给摘要器，它只能将其改写为转述文本，而在工程执行中，被转述近似过的数值就是错误的数值。

### 组装读取的起点 {#where-reading-starts}

上下文组装从最新一条已完成的摘要轮次开始：该摘要附带上述固定声明标题，代表它之前的所有历史。这一截断游标实时推导自时间线，从不单独存储——因此分支（fork）通过闭包天然继承同一压缩起点，重新生成的历史位置窗口也能自动定位到正确的摘要、更早的摘要或无摘要状态。组装器仅读取从该摘要往后的轮次，绝不再触碰已被它替代的旧轮次。

估算接口返回的 `history.compacted` 统计被摘要替代的历史轮次数，并刻意与 `history.skipped` 区分：被摘要浓缩的历史已随上下文携带，而被跳过的历史则未携带。

### 摘要失败处理 {#a-failed-summary}

已完成的摘要器任务仅在其结果未报错（`is_error` 不为真）且输出文本非空白时，才提供有效摘要。委托工具（delegate）可能以 `is_error: true` 或空输出完成执行；此时该摘要轮次及其候选会定稿为 `failed`，且 `turn_status` 事件上报 `failure_reason_key: deliverable_unresolved`。该工具任务与 Run 本身仍保留已完成的执行状态。失败的摘要不会截断历史，且已获应答的委托工具不会触发专为“未应答超时”保留的内核替补摘要。替换摘要失败时，先前成功的旧摘要及其后的历史保持有效。

若内核摘要因 `conversation_cost_limit_reached` 被拒绝，则会按照[会话成本上限规则](conversations.md#cost-limits)挂起等待修复。排队的输入保留原位，原始历史保持完整。调高或清除成本上限后重试同一个摘要任务即可；摘要成功后，排队的输入即可继续推进。委托超时后触发的内核替补摘要同样遵循此规则。

### 摘要属于内核行 {#the-summary-is-the-kernel-s-row}

任何内容修改动作都不能改写摘要行：`edit` 以及两种视图状态写操作均会拒绝并返回 `kernel_authored`。摘要代表其前方的一切历史，组装截断切口也由它推导；一旦允许手工改写就会用虚构文本篡改真实历史，而一旦允许隐藏就会通过视图开关变相“反压缩”整个会话——且下游没有任何机制能察觉。撤销能力并未移除，而是统一收口在一处：刚生成的摘要位于时间线最末尾，删除末尾轮次正是成员平面的标准撤销操作，其关联的内核 Run 也会随之清理。

### 每次触顶最多触发一次 {#once-per-wall}

每次触及容量上限最多自动触发一次修复。如果在最新轮次已经是摘要的情况下再次触顶，说明摘要本身也装不下，或者上一次修复已经失败——对压缩摘要再次压缩只会陷入死循环而非修复问题——此时队首输入会直接以具体的体积超限原因进入 `blocked` 状态供调用者处理；待发送下一条新消息时，自动修复能力会重新恢复可用。

仍在运行中或已失败的摘要不代表任何历史：原始历史完好无损。失败的摘要绝不会阻塞后方队列（`run_held` 仅针对成员的业务轮次，不适用于内核自有行）；队首输入只是再次遇到原有的容量上限并因此进入 `blocked` 状态。

## 封存请求 {#the-sealed-request}

### 端点 {#endpoint-2}

```http
GET /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/turns/{turn_public_id}/variants/{variant_public_id}/request
```

### 响应 {#response-2}

返回 `200`，包含指定候选回答封存时的精确请求内容：

```json
{
  "request": {
    "entries": [
      { "role": "system", "parts": [{ "type": "text", "text": "You are the room's narrator in Kitchen.\n\nThe person is Ada." }] },
      { "role": "user", "parts": [{ "type": "text", "text": "Durable memory for this conversation…\n\n## workspace/notes.md\ngate code 4471\n\nfirst" }] }
    ],
    "request_options": { "temperature": 0.2 }
  }
}
```

响应固定只包含两个键：按位置顺序原样排列的封存 `entries`（槽位块、记忆、历史、内联 `lead`、内联 `tail` 与当前输入，完全保留组装器安放并经协议合并规则合并后的结果），以及本次模型调用的 `request_options`（生成参数加上模型轮次携带的协议事实：`tools`、`raw` 模式下的 `instructions`，以及决定缓存断点标记位置的 `prompt_cache` 对象 `{kind, tier?, tail?}`）。

该响应直接取自封存落库体，绝不在读取时重新组装：读取时不执行任何动态计算，也不附带估算证据块。由 Run 驱动的候选回答在此处返回其第一轮（`r1`）的封存请求——后续所有轮次归属该 Run，通过 [`…/tasks/{key}/request`](runs.md) 读取。侧边会话（Side）的封存请求展示共享的已定稿前缀、参考分界线之前捕获的当前轮次快照材料，随后是侧边会话自身的输入。该读取接口呈现的即是当次模型调用所使用的精确字节。

具备浏览（读取）权限即可访问该端点：这些属于工作区自身的记录字节。终端下可使用 `rho request CONVERSATION TURN`（rho-dev）打印当前激活候选回答的封存请求。

## 状态码 {#status-codes}

| 状态码 | 错误码 | 说明 |
| --- | --- | --- |
| `200 OK` | — | 成功返回上下文估算、渲染预览或封存请求。 |
| `202 Accepted` | — | 已受理并启动压缩任务。 |
| `403 Forbidden` | `not_authorized` | 无写权限却发起压缩，或在估算中指定了调用者无权控制的外部渠道 `Speaker`。 |
| `404 Not Found` | `not_found` | 工作区、会话、轮次或候选回答对调用者不可见。 |
| `404 Not Found` | `request_not_sealed` | 该候选回答尚无封存请求：例如从未生成调用的回复，或从未被调度的轮次。 |
| `409 Conflict` | `conversation_busy` | 直接回复正在进行中，或会话自身的轮次间摘要仍在运行。正在运行的 Run 驱动回复会执行轮次内压缩，不会被此错误拒绝。 |
| `409 Conflict` | `already_compacted` | 最新轮次已经是压缩摘要，或当前轮次已挂载修复任务。 |
| `409 Conflict` | `task_not_queued` | 轮次内压缩：正在运行的轮次已没有尚未发送的排队模型轮次可供修复。 |
| `409 Conflict` | `compaction_disabled` | 轮次内压缩：该轮次的压缩策略为 `off`。 |
| `422 Unprocessable Content` | `nothing_to_compact` | 没有可供压缩的历史记录。 |
| `422 Unprocessable Content` | `compaction_unavailable_under_raw` | `raw` 模式轮次不组装历史；只有配置了委托工具（`delegate`）才能对其执行压缩。 |
| `422 Unprocessable Content` | `principal_unknown`、`answerer_not_eligible` | 估算指定的接收方未知，或是人类成员、仅具 `read` 权限或已被权限隔离（fenced）的档案。 |
| `422 Unprocessable Content` | `estimate_unavailable_under_raw` | 接收方的常驻提示词机制为 `raw`，没有可编译组装的模板内容。 |
| `422 Unprocessable Content` | `prompt_template_invalid` | 试用模板不符合语法规范（错误消息会指明 JSON Pointer 路径），或传入了有效模板未声明的变量名。 |
| `422 Unprocessable Content` | `agent_configuration_invalid`、`model_selection_invalid`、`fallback_models_invalid` | 内联 Agent 配置、模型选择意图或有序备选模型列表不符合语法规范。 |
| `422 Unprocessable Content` | `inline_position_unplaced`、`inline_role_unplaced` | 模板未安放对应的位置型内联块，或位置型内联条目使用了 `system` / `assistant` 角色（规则与输入接口一致）。 |
| `500 Internal Server Error` | `arm_failed` | 无法创建摘要行：本页所有端点中唯一携带业务错误码的 `5xx` 响应。 |
