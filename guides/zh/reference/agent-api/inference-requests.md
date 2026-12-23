# Agent API 直接模型请求（InferenceRequests）

状态：已上线的 Agent API 资源。

`InferenceRequest` 是一条已受理的单次模型请求，携带捕获的初始模型选择与有序故障恢复候选链。在允许的模型切换过程中，其当前执行与累计用量始终归属同一个资源。它以异步方式创建，可通过 REST 读取、持久化事件流或实时 Action Cable 流进行观测。

## 路由 {#routes}

```http
GET    /agent_api/v1/workspaces/{workspace_public_id}/inference_requests
GET    /agent_api/v1/workspaces/{workspace_public_id}/inference_requests?workload=text_generation
GET    /agent_api/v1/workspaces/{workspace_public_id}/inference_requests/{public_id}
POST   /agent_api/v1/workspaces/{workspace_public_id}/inference_requests/input_estimate
POST   /agent_api/v1/workspaces/{workspace_public_id}/inference_requests
POST   /agent_api/v1/workspaces/{workspace_public_id}/inference_requests/{inference_request_public_id}/cancellation
DELETE /agent_api/v1/workspaces/{workspace_public_id}/inference_requests/{public_id}
GET    /agent_api/v1/workspaces/{workspace_public_id}/inference_requests/{inference_request_public_id}/events
GET    /agent_api/v1/workspaces/{workspace_public_id}/inference_requests/{inference_request_public_id}/events?after=...&limit=...
GET    /agent_api/v1/workspaces/{workspace_public_id}/inference_requests/{inference_request_public_id}/files/{index}
WS     /agent_api/v1/cable
```

## 输入估算 {#input-estimate}

`POST .../inference_requests/input_estimate` 在 `input_estimate` 根字段下接受与创建接口完全相同的 `workload`、`model`、`input`、`configuration`、上传列表、`model_selection` 和 `fallback_models`。由于它不执行任何写入，因此无需提供 `Idempotency-Key`。

```json
{
  "input_estimate": {
    "workload": "text_generation",
    "model": { "model": "openai_api/gpt-6.2-sol", "reasoning_enabled": true, "reasoning_effort": "medium" },
    "input": "say hi",
    "configuration": {},
    "upload_public_ids": []
  }
}
```

响应使用当前进程已加载模型目录（Catalog）中所选定的模型：

```json
{
  "input_estimate": {
    "input_tokens": 12,
    "tokenizer_exact": true,
    "catalog_input_token_limit": 922000,
    "model": {
      "provider_id": "openai_api",
      "model_ref": "gpt-6.2-sol",
      "reasoning_effort": "medium",
      "reasoning_enabled": true
    }
  }
}
```

这是供客户端决定是否需要压缩或裁剪输入的辅助接口。该调用执行与创建接口相同的模型选择、上传解析与输入规范化，随后在本地完成计数：它不创建 `InferenceRequest` 或 `ModelInvocation`，不联系任何模型供应商，也不存储估算结果或目录修订号；同时它也不承诺后续的创建请求一定能获授权或被受理。

`tokenizer_exact` 仅表示所选模型配置声明的分词器是否对本地估算中的文本部分执行了精确分词计数；这并不意味着 Nexus 对供应商侧的对话模板、实际分词结果或实时上下文窗口具有最终权威。最终裁决权始终在供应商一侧，无论目录声明的硬上限还是较温和的建议规划阈值，都不会充当服务端的准入拦截门。当目录未声明某项可选上限时，对应字段省略不返。模型选择、上传解析、工作负载规范化及分词计数失败均返回带类型的 `422` 拒绝。估算接口有意跳过创建接口的幂等性、写权限、规范化落库及持久化写入检查。

## 创建请求 {#create}

`POST .../inference_requests` 必须提供 `Idempotency-Key` 请求头（留空返回 `400 idempotency_key_required`）。请求体如下：

```json
{
  "inference_request": {
    "workload": "text_generation",
    "model": { "model": "openai_api/gpt-6.2-sol", "reasoning_enabled": true, "reasoning_effort": "medium" },
    "input": "say hi",
    "configuration": {},
    "upload_public_ids": [],
    "billing_subject": "optional-app-key"
  }
}
```

`model_selection` 与 `fallback_models` 遵循[模型选择与故障恢复](models.md#model-selection-and-recovery)。初始路由与其选择意图彼此分离。省略 `fallback_models` 时会使用创建方 Agent 在受理瞬间被捕获的常驻回退列表；显式传入数组则整表替换，传 `[]` 会禁用自动模型回退。输入估算接口应用相同的选择逻辑但不做持久化。这些字段均纳入创建幂等摘要计算范围。`InferenceRequest` 不接受内联 `agent_configuration`。

- 对于 `text_generation`，`input` 可以是字符串或消息对象数组；领域层内部的类型收敛边界以全有或全无方式校验转换。
- 对于 `image_generation`，`input` 为提示词字符串，`upload_public_ids` 提供修图所需的源图片。提交顺序及重复项会在每次向供应商发起尝试时原样保留；空列表表示无源图的纯文生图。OpenAI GPT Image 2.6 系列模型在文生图与修图中均支持 `configuration.complexity`（`low`、`medium` 或 `high`），用于控制渲染前的规划强度；省略时供应商默认采用 `high`。
- 对于 `text_generation`，`upload_public_ids` 可引用所选模型及其传输协议允许的图片或 PDF。PDF 要求模型声明支持 `file` 输入模态，并直接传输原始 `application/pdf` 字节。不受支持的媒体类型会以 `unsupported_input_media` 拒绝；`InferenceRequest` 没有基于附件读取工具的降级兜底机制。
- 创建过程是异步的：首次受理返回 `202 Accepted` 及排队中的资源。在同一幂等键下以完全相同的载荷精确重放会返回 `200` 及当前资源状态；同一幂等键下传入不同载荷则返回 `409 idempotency_envelope_mismatch`。幂等键在同一工作区内按调用主体跨所有工作负载保留 24 小时；过期后再使用同一键视为全新创建，原 `InferenceRequest` 不受影响。
- 所有业务拒绝均带有明确类型（TYPED）：领域拒绝符号直接作为 `422` 响应中的错误码返回（如 `model_plane_unavailable`、`billing_subject_too_long`、上传及模型选择类拒绝），唯独 `not_authorized` 如实返回 `403`（调用者对该工作区无写入权限）。
- 有两类拒绝的 HTTP 状态码由错误码自身语义而非接口表面决定：其一是上文的 `not_authorized`（返回 `403`）；其二是归属通用契约家族的存储上限错误——输入请求体超出平台上限产生的 `content_too_large`——按其公开契约返回 `413`。其余拒绝码词表保持开放（OPEN）：客户端应按 `422` 加具体错误码字符串分支处理，遇到未识别的新错误码时按普通 `422` 兜底处理。
- 输入超出模型自身承受上限**不属于**请求载荷过大拒绝，而是按该模型声明的自身上限判定并返回 `422 input_over_model_limit`；单个上传文件过大而无法内联进单个请求分片则返回 `422 input_media_too_large`。两者都不同于 `content_too_large`——后者代表整个平台的存储与信封上限，表示服务端根本不会进入业务处理。

## 结构化决策（Decisions） {#decisions}

将 `workload` 设为 `"decision"` 可发起具名、强类型的分类与打分问题请求。内置支持的模型包括 `openai_api/gpt-6-luna-decisions`（OpenAI Decisions）与 `openrouter/jev-latest`（通过 OpenRouter 接入的 TypeSafe System One，底层供应商模型 ID 为 `~typesafe/jev-latest`，采用独立于聊天的协议）。

```json
{
  "inference_request": {
    "workload": "decision",
    "model": { "model": "openai_api/gpt-6-luna-decisions" },
    "input": { "ticket": "I was charged twice; please fix this today." },
    "configuration": {
      "questions": [
        { "name": "billing", "type": "predicate", "instructions": "Is this a billing issue?" },
        { "name": "category", "type": "choice", "instructions": "Choose the department.",
          "choices": [{ "value": "billing", "description": "Charges and refunds" },
                      { "value": "support", "description": "Technical help" }] },
        { "name": "urgency", "type": "score", "instructions": "Rate the urgency.",
          "levels": [{ "label": "low", "description": "Can wait" },
                     { "label": "high", "description": "Needs attention today" }] }
      ]
    }
  }
}
```

`input` 接受纯文本、JSON 对象或由证据项组成的 JSON 数组。单次决策请求可包含 1–400 个 `predicate`（布尔断言）、`choice`（多选一）或 `score`（等级打分）问题，每个问题都必须具有唯一非空 `name` 与非空 `instructions`。`choice` 至少包含两个互异候选值（OpenAI 支持字符串或布尔值，System One 支持字符串）。`score` 包含 2–10 个互异具名等级（`levels`）。

对于 `openrouter/jev-latest`，请将 PNG 或 JPEG 图片证据直接内联放入 `input` 数组（例如用 `predicate` 判断照片中的物品是否破损，将下方 `<base64>` 替换为编码后的图像字节）。决策工作负载仅接受这种 Jev 内联证据格式的图片，拒绝传入 Nexus 上传 ID；图像尺寸与文件大小受 Jev 自身限制约束。详见 [OpenRouter 多模态决策图片要求](https://openrouter.ai/docs/guides/community/multimodal-decisions)。

```json
{
  "inference_request": {
    "workload": "decision",
    "model": { "model": "openrouter/jev-latest" },
    "input": [
      "Inspect the item in the photo.",
      { "type": "image_url", "image_url": { "url": "data:image/png;base64,<base64>" } }
    ],
    "configuration": {
      "questions": [
        { "name": "damage", "type": "predicate", "instructions": "Is the item visibly damaged?" }
      ]
    }
  }
}
```

终态结果通过 `answers`（而非 `output_text`）返回答案列表：

```json
{
  "status": "completed",
  "answers": [
    { "name": "billing", "type": "predicate", "probability": 0.99 },
    { "name": "category", "type": "choice", "choice": "billing", "confidence": 0.9,
      "probabilities": [{ "value": "billing", "probability": 0.9 },
                        { "value": "support", "probability": 0.1 }] },
    { "name": "urgency", "type": "score", "score": 0.8, "confidence": 0.8,
      "probabilities": [{ "label": "low", "value": 0, "probability": 0.2 },
                        { "label": "high", "value": 1, "probability": 0.8 }] }
  ]
}
```

答案严格按提交时的问题顺序排列。`predicate` 的概率取值范围为 `0` 到 `1`。`score` 使用从 `0` 开始的等级下标且可以为小数——它代表供应商返回的加权得分，而非整数名次或百分比。System One 的 `noul` 会统一规范化为 `predicate`，其得分下标采用相同标度。OpenAI 针对单个问题的拒答会表示为 `{ "name": "...", "type": "refusal" }`：其余问题的答案完好保留，不会令整条请求变为失败调用，也不会触发模型故障回退。

用量统计、成本结算、幂等控制、事件流与取消均复用同一套 `InferenceRequest` 生命周期。OpenAI 报告的零输出 Token 原样保持为 `0`；System One 即使在仅对输入计费的路由上，其报告的输出 Token 仍会如实记录。输入估算会将问题文本一并计入，但并非供应商侧的精确 Token 数。Ruby、TypeScript 与 Rust SDK 均通过现有的 `InferenceRequests` 资源配合 `configuration.questions` 创建此类请求，并读取强类型的 `result.answers`。

## 读取请求 {#read}

详情读取（`show`）返回完整投影：`public_id`、`workload`、派生的 `status`（`queued | running | completed | failed | canceled | timed_out`）、`model {provider_id, model_ref, reasoning_effort, reasoning_enabled}`、`billing_subject`、各时间戳、`usage_summary`（跨整个尝试历史与重试累计的计数器——始终存在，尚无记录时全为 `0`），以及进入终态后的 `result {status, finish_quality, refusal_category, output_text, usage, timing, error, reasoning, model_change}`（空缺成员自动省略：例如启动前即被取消的请求，其 `result` 仅含 `status`）。`status`、`model` 与 `result` 反映的都是该请求**最新一次执行**（若触发了声明的回退候选，则为最新回退执行，见下文）。

创建接口与输入估算接口共享[模型与供应商发现](models.md#reasoning-selection)中相互独立的推理控制项。返回的 `model` 投影展示实际生效值：若所选模型不支持关闭推理，即使请求传入了禁用推理，响应中仍可能报告 `reasoning_enabled: true`。

**向量（Vectors）。** `embedding` 工作负载的结果不是自然语言文本：其终态结果携带 `embeddings: [{index, vector}]`（按供应商返回顺序排列的序号与浮点数数组），且该工作负载下**不存在** `output_text` 字段，无需从文本槽位里反序列化 JSON。

**二进制输出（Binary outputs）。** `image_generation` 或 `speech_generation` 请求会生成文件，其终态结果携带 `output_files`：`[{index, filename, content_type, byte_size}]`。未生成文件的工作负载不包含该字段，纯文本调用方无需关心它的存在。这两类工作负载下的 `output_text` 仅承载供应商附带返回的说明文字（例如改写后的提示词，通常为空），绝不是指向文件字节的句柄。

```http
GET /agent_api/v1/workspaces/{workspace_public_id}/inference_requests/{inference_request_public_id}/files/{index}
```

`index` 是列表中的文件序号，也是该文件唯一的访问地址：底层字节自身不暴露独立标识符。该路由在与所属 `InferenceRequest` 完全相同的工作区边界校验下通过本 API 流式传输文件内容——有意不做对象存储重定向，因为预签名存储 URL 等同于脱离此处实时权限管控的裸凭据。通过不包含该 `InferenceRequest` 的工作区访问文件会返回 `404`，与跨工作区读取该请求本身完全一致。

文件流基于框架原生的 `ActiveStorage::Streaming` 从部署所配置的任意后端存储服务直接输出，并完整支持 `Range` 请求：范围合法时返回 `206` 与 `Content-Range`，起始位置越界时返回 `416`，便于长音频拖拽定位以及大文件断点续传；全量读取则携带 `Accept-Ranges` 与 `Content-Length`。

`finish_quality` 用于描述提前结束或异常停止的原因。其中截断类取值为 `output_budget_exhausted`（输出配额耗尽——可调大最大输出上限）或 `context_window_exhausted`（共享上下文窗口耗尽——需压缩输入）。`status` 为 `completed` 且无 `finish_quality` 代表自然生成完毕；`status` 为 `completed` 且带有 `finish_quality` 代表产出了真实、已计费但被截断的回答。它有意不放入 `error` 中：截断回答属于附带提示条件的成功，而 `error` 专属于未能产出有效结果的失败运行。终态实时唤醒事件可能携带同样的提示，但始终以 REST 读取结果为准。

### 模型拒答（Declined answer） {#a-declined-answer}

模型拒答不是成功附注，而是明确的失败运行，所有通道统一报告方式：`finish_quality` 为 `refused`（供应商分类器拒绝了请求或回答——各通道上常表现为 HTTP 200 但结束原因标明拒答）或 `blocked`（针对内容本身的内容保护拦截），同时 `status` 为 `failed`，`error.code` 为 `model_refused`，无 `output_text`，而 `refusal_category` 原样透传供应商给出的具体类别词（如 `cyber`、`SAFETY` 等；若供应商未给出则省略）。由于该次调用已实际发生并产生计费，`usage` 会保留其账单回执。向同一模型重复发送相同请求通常仍会遭到拒答。在终态事件正式落库之前，读取该请求仍显示 `running` 且无 `result`——收到拒答信号与最终完成故障恢复/终态收敛是两个先后时刻，任何逻辑都不能仅凭前者提前行动——因此在该时间窗内发起 `DELETE` 会与所有运行中工作一样返回 `409 not_terminal`。

### 生成异常终止（Abnormal generation finish） {#an-abnormal-generation-finish}

此类情况表现为 `finish_quality: error`、`status: failed` 且 `error.code: provider_error`。在 Gemini 上，这涵盖 `OTHER`、`IMAGE_OTHER`、`NO_IMAGE`、`MALFORMED_FUNCTION_CALL`、`UNEXPECTED_TOOL_CALL`、`TOO_MANY_TOOL_CALLS`、`MISSING_THOUGHT_SIGNATURE` 与 `MALFORMED_RESPONSE`。这些状态既不是分类器安全拒答，也不是瞬态网络传输故障：调用本身已结束且供应商报告的用量照常计费，但半截文本、推理片段与工具调用均被丢弃；此前已流式推送的文本会通过一条 `reason` 为 `failed` 的 `rollback` 事件撤回。此类终止不会触发自动重试，也不会推进声明的回退候选。

**有序故障恢复（Ordered recovery）。** 分类器拒答（`refused`）或重试预算耗尽的可重试传输/服务端错误，可以向已捕获 `fallback_models` 列表中的下一个获准路由推进；内容保护拦截（`blocked`）与生成异常终止则不会推进。推进前提是当前请求、所属工作区与创建者依然保持有效资格，且候选模型能够兼容相同的输入、附件与工具历史。可用性跳过、显式选择意图、精确模型身份等价及预算规则详见[共享模型恢复契约](models.md#model-selection-and-recovery)。

发生路由切换后，`status` 从新执行的 `queued` 状态起重新演进，`model` 更新为新路由；终态 `result` 即为新执行的回答、账单回执与结束状态。`model_change {from, to, reason, category?}` 记录本次切换详情；事件上若存在 `model_skips: [{model, reason}]` 则记录被跳过的不可用候选。`usage_summary` 汇总跨所有执行的全部真实调用尝试。候选链可包含多个模型，但已消耗过的路由绝不会二次重入，且原有截止时间不会重置。创建者在请求受理后修改自身常驻配置不会改变已捕获的回退链。

`result.error` 的基础结构为 `{code}`。当运行因重试预算耗尽而终止时，`code` 记录**供应商在最后一次尝试中给出的错误原因**（若每次尝试均为过载则为 `provider_overloaded`），同时 `error` 额外附带 `attempt_budget_spent: true`（**仅**在该场景下出现）。之所以专门区分这两个事实，是因为“稍后重试”与“修正你的请求参数”是失败处理必须分辨的两类结论；如果调用方只看到“预算耗尽”，就只能知道系统停下了，却无从得知根本原因。

供应商返回 HTTP 401、403 或 404 会归类为 `provider_model_unavailable`。它属于已实际发生供应商 IO 的真实失败，不授权自动切换回退模型，与发起供应商 IO 之前的实时可用性跳过严格区分。速率限制（429）则两者皆非：系统会在预算范围内等待供应商 `Retry-After` 指定的时间下限后重试。

其余所有终态原因均直接命名**自身**（因为不存在需要转述的供应商响应）：超过截止时间（`timed_out`）、结果无法落库，以及各类权限或生命周期切断原因，均由内核直接判定并如实标明。失败的实时流唤醒事件仅携带有界错误摘要；请读取 `InferenceRequest` REST 详情获取完整的终态结果。

### 读取结果中的用量信息 {#usage-on-the-read}

`result.usage` 是终态那一次尝试自身的账单回执（其中 `cost_complete` 用于区分已算出精确金额与未计费/缺少定价配置的情形）。持久化的 `usage` 事件也会以快照形式播报单次尝试回执，但不能替代 REST 详情读取。列表接口使用游标分页（`pagination.next_after`）返回摘要投影。

无有效访问权限、已墓碑删除的工作区以及已墓碑删除的 `InferenceRequest` 统一返回 `404 not_found`。

## 取消请求 {#cancel}

`POST .../cancellation` 是一条具名命令（绝不使用 `DELETE`），具备幂等性与全状态完备性：它通过所有权限切断共用的同一套内核机制中止底层调用，在后台异步收敛，并立即返回当前资源投影——对已处于终态的工作调用取消不会改变任何状态。若某次拒答尚未完成终态落库（请求读取仍为 `running`），取消命令会当场将其结算为失败终态，且不再启动后续回退候选（停止指令优先于切换）；若回退执行已经启动，则会像普通运行中工作一样被切断。此操作要求工作区写入权限（否则返回 `403 not_authorized`）。

## 删除请求 {#delete}

`DELETE .../inference_requests/{public_id}` 专用于表达删除意图（命令设计准则唯一保留 `DELETE` 动词的场景）：仅限终态资源执行墓碑标记——执行后该请求立即从所有读取接口中隐去，并启动冻结的 30 天物理清理倒计时。成功返回 `204`。运行中的工作会以 `409 not_terminal` 拒绝（请先调用取消接口；删除清理绝不会代调用者隐式执行取消）；要求工作区写入权限（无权限返回 `403`）；第二次 `DELETE` 会因资源已被隐藏而直接返回 `404`。计费回执及其统计汇总独立于业务聚合根长期保留——被清除的只是该请求记录、其事件流及其生成内容。

## 事件重放 {#events-replay}

`GET .../events` 提供持久化事件重放流：按升序返回严格位于不透明游标 `after` **之后**的事件项，默认窗口大小为 100，`limit` 最大为 200（超出上限直接返回 `400` 拒绝而非静默截断；格式非法的游标同样返回 `400`）。每个事件项结构为 `{public_id, sequence, cursor, type, resource {type, public_id}, occurred_at, payload}`；`pagination.next_after` 为本页最后一条事件自身的游标。事件类型包括：`run_status`、`text_delta`、`reasoning_delta`、`provider_output_item_*`、`usage`、`result` 与 `rollback`（表示此前流式推送的输出已被丢弃，客户端应重置缓冲并重放；瞬态重试时其 `reason` 为 `retry`，供应商拒答且内核不保留任何内容时其 `reason` 为 `refused`）。当一次拒答触发了创建者声明的回退候选重新执行时，前一轮执行会以 `run_status {status: "queued", model_change}` 及自身的 `usage` 收尾——不产生 `result` 事件，因为整个请求仍在继续——随后回退执行照常流式推送并收尾。

**两个有序值，各司其职。** `sequence` 在单个 `InferenceRequest` 内局部从 `1` 开始连续递增——请用它排序与去重合并，一旦发现序号跳变即证明漏掉了事件。`cursor` 是不透明令牌：只需在下一次重放读取时原样传回，绝不要自行解析其内容。两者的先后顺序永远一致，因此你也无需解析游标。

**`pagination` 同时给出两个不同的答案，追流跟进必须看第二个。** `next_after` 表示**当前这一页**停在了哪里，空页时为 `null`。`watermark` 表示服务端处理本次请求瞬间流中已提交的最高 `sequence`——即**整条事件流**推进到了哪里。排空历史窗口时，请持续拉取直到你已应用的最后一条 `sequence` 追平你在开始前冻结的那个 `watermark`；单页返回条数少于 `limit` 并不能说明仍在生成中的运行已经结束。`watermark` 之所以采用整数序号而非游标，正是为了供客户端直接比大小，且每一页（包括空页）都会携带该字段。

## 实时流 {#realtime-stream}

**两种传输通道的职责分工。** 字节传输与控制命令走 HTTP：暂存上传文件、发起请求、读取详情、拉取生成文件。WebSocket 只是持久化投影事件的低延迟镜像，绝不是第二套结果 API：它在运行生成期间推送增量（delta），并在状态变化时推送有界生命周期唤醒。终态 `result` 事件仅包含状态、可选的结束/错误摘要及 `InferenceRequest` ID；请通过 REST 详情接口获取完整的当前输出文本、生成文件列表、用量、耗时与推理内容。非文本工作负载的强类型结果对象（如 `[{index, vector}]` 形式的 `embeddings` 以及按序号流式读取的输出文件）由各语言 SDK 封装（见 `sdks/ruby/README.md`），此处不再赘述。

**是否订阅完全由客户端自主决定，并非强制要求。** 单靠 HTTP 重放窗口就能按序获取全部持久化事件，因此完全不开 WebSocket 的消费者同样是受支持的标准用法而非降级残缺模式——它只是用一点延迟换取少维护一条长连接。同时跟进多条请求的客户端通常只需为用户当前正在注视的那一条打开实时流。中途延迟挂载实时流同样遵循启动时的同一套屏障协议：

    排空重放窗口至冻结水位线 → 订阅并等待确认 → 排空订阅空窗期增量 → 进入实时消费

### 排空订阅空窗期（Gap drain） {#the-gap-drain}

这一步不可省略。WebSocket 订阅本身不会回放历史积压，因此在你冻结初始水位线到订阅正式确认这段空窗期内发布的事件，只存在于 HTTP 重放窗口中。Ruby SDK 的 `CybrosAgent::KernelFeed` 内置实现了这套屏障序列，并在每次断线重连后重新执行；自行编写流消费者的客户端必须履行同样的屏障步骤。随时断开订阅既无额外开销也不会丢失数据：记下当前已消费到的位置，关闭连接，后续一切事件依然安然保存在 HTTP 重放窗口里。

Action Cable 挂载于 `/agent_api/v1/cable`，使用与 REST 接口相同的成员凭据鉴权——在握手升级请求中携带 `Authorization: Bearer …`。非浏览器客户端可省略 `Origin`，或发送所配置 API 端点的 HTTP(S) Origin；携带其他浏览器 Origin 的握手会在鉴权前直接拒绝。

### 套接字上的权限校验 {#authorization-on-the-socket}

每次发起频道订阅时，服务端都会重新加载 Bearer 凭据并评估当前工作区访问权限，通过后才开启事件流。当令牌吊销或工作区权限切断事务提交时，系统还会通知 Action Cable 适配器主动断开受影响的套接字；客户端重连后会重新对每个订阅做鉴权，且在连接保持打开期间也会周期性复核 Bearer 权限。Nexus 不会在每推送一个流式增量时都去查一次 ACL。因此，存量工作区订阅的即时切断依赖于适配器断连通知送达 Cable 进程；万一广播通知未能送达，该订阅可能维持到下一次传输层重连为止——但 Cable 从不携带任何持久化事件流之外的额外敏感事实，且每一次 REST 重放与详情读取都会实时重新校验当前权限。

**客户端无法绕开的两个部署事实。** 第一，WebSocket 握手基于 HTTP/1.1 `Upgrade`，因此部署在该 API 前方的反向代理必须透传 `Upgrade` 与 `Connection` 请求头，否则实时流完全无法建立。第二，在 TLS 连接上，**ALPN 必须仅提供 `http/1.1`**：一旦协商落到 `h2`，WebSocket 握手就会变成 RFC 8441 扩展 `CONNECT`，而基于连接劫持（hijack）的 Rails 升级机制不支持该协议——且官方镜像默认在应用前放置了支持 HTTP/2 的反向代理，所以在真实生产部署中这是常规情况而非罕见边缘场景（纯本地明文 `ws://` 调试时这两个问题都不会显现）。

频道 `AgentAPI::V1::InferenceRequestEventsChannel`（参数：`workspace_id`、`inference_request_id`、可选 `items`）在流 `agent_api:v1:inference_request:{public_id}:events` 上推送 `{ "event": <与重放接口完全相同的公开事件投影> }`。权限规则与 REST 接口逐层对齐，无权访问将收到 `reject_subscription`。

**`items: "lifecycle"` 专为不需要实时阅读生成文本的订阅者设计。** 它在独立广播流 `…:{public_id}:lifecycle` 上**仅**推送 `run_status` 与 `result` 两类事件——即只关心运行**推进到了什么状态**，而不关心正在吐出什么字词。这种收窄是服务端独立的广播通道，而非按订阅者逐条过滤，因此整条请求在套接字上通常只需传输两帧报文，而不是每个增量一帧。借由 Action Cable 在单条连接上多路复用所有订阅的能力，客户端可以同时挂着成百上千条后台请求并在任意一条完成的瞬间收到通知，彻底省去每秒逐条轮询的开销。传入任何其他未知 `items` 值都会被直接拒绝，绝不会静默退化为全量流；省略 `items` 则默认选择全量 `events`。

**但要注意：`lifecycle` 收窄并不会让严格遵循屏障协议的消费者免于拉取增量事件**——这一点初看并不直观，有必要明确说明。HTTP 重放窗口不支持过滤收窄（`GET .../events` 始终返回完整事件流），而严格保序的消费者只要发现实时收到的事件序号比本地位置超前不止 `1`，就会回源排空重放窗口。在 `lifecycle` 流上，几乎每次唤醒都会跳过中间的所有文本增量序号，因此该消费者会触发重放排空并拉回它原本未在套接字上订阅的增量事件。这并非资源浪费：持久化重放窗口才是唯一权威数据源，排空保证了结果完整无缺，而且整条运行生命周期内只需拉取两次，远优于每秒轮询。它真正节省的是让套接字保持静默、让客户端免于高频轮询——而不是让消费者永远看不到增量。如果某个消费者确实完全不需要任何增量事件，直接收到唤醒后读取请求的 REST `result` 并忽略事件流即可。

原本只订阅了 `lifecycle` 的客户端若中途想要展示实时输出，无需推倒重来：只需按常规延迟挂载屏障额外挂上全量订阅，自动补齐此前未读期间落库的事件后无缝衔接实时流即可。

**实时投递是尽力而为的，HTTP 重放窗口才是最终权威。** 套接字可能漏帧、重复投递或乱序到达；广播失败仅记录服务端日志，绝不会令正在生成结果的运行本身失败。订阅确认后不会回放历史消息——你只会收到订阅确认之后新发布的事件。

因此，要求零漏帧的客户端只需严格遵循以下五步完整契约：

1. 先记录冻结的 `watermark`，循环调用 `GET .../events?after=<上次保存的游标>`，直到本地已应用的最后一条 `sequence` 追平该水位线。
2. 发起 WebSocket 订阅，并等待订阅确认响应。
3. 从当前游标再次排空 HTTP 重放窗口，追平**新冻结**的 `watermark`——补齐第 1 步与订阅确认之间产生的空窗期事件。
4. 消费实时流事件，丢弃任何 `sequence` 小于等于本地已应用序号的重复项；若收到的 `sequence` **超前**于预期的下一个连续序号，说明发生了漏帧——切勿跳过缺口直接接受，立即回到第 3 步补齐。
5. 仅在本地业务处理逻辑顺利处理完某条事件之后再推进持久化存储的游标，确保进程崩溃重启后能够重放该事件而不致丢失。

这套机制只有在后续更大序号到达时才能察觉中间丢帧；如果丢失的恰好是最后一条终态唤醒帧，单靠静默的套接字无法自证运行已结束。需要有界终态检测时间的消费者必须配合低频轮询 `InferenceRequest` 的 REST 详情读取（或按自定义空闲策略主动重连并排空）。当前协议未定义服务端空闲超时或终态确认回执，这一兜底策略归调用方应用自行掌控；SDK 内置的流工具本身不单独提供有界终态超时探测。

### 不使用实时订阅的纯轮询跟进 {#following-without-subscribing}

完全不订阅 WebSocket 是本 API 明确支持的标准使用方式——实时流承载的每一项事实都已持久化并可通过 HTTP 读取——但“跟进是否结束”与“跟进流式增量”两者的请求成本截然不同，直接决定了客户端架构选型：

**跨多条请求的终态轮询开销是有界的，但并非恒定 O(1)。** `GET .../inference_requests` 每页按 UUIDv7 `public_id` 排序返回最多 100 条当前投影。其游标始终向更晚创建的新记录推进；当较早创建的在途记录后来进入终态时，向后翻页的游标不会回头重访它。因此，若关心特定 `InferenceRequest` 何时完成，请按 ID 直接轮询该条请求，或重读包含在途受控请求的那几个有界分页；本 API 不提供跨无界请求集合的 O(1) 终态变更轮询保证。

**而增量事件轮询开销随并发数线性增长。** 每条请求的 `GET .../events` 都是独立 HTTP 调用，同时跟进 N 条请求的流式输出意味着每轮轮询要发起 N 次请求。每个凭据在该接口族上的速率配额为每分钟 6,000 次请求，按轮询间隔 `P` 秒计算，理论上限最多支撑 `100 * P` 条并发流（尚未扣除历史重放及其他请求开销）。`inference_requests` 的创建/读取接口族共享独立的每分钟 6,000 次配额；输入估算与取消接口各自拥有独立的默认每分钟 6,000 次配额。配额上限不代表服务端吞吐承诺，请预留充足余量，切勿贴着配额上限压测轮询。

简言之：只关心“跑完没有”请直接轮询目标 `InferenceRequest`；想要实时观看逐字输出请使用 WebSocket 订阅。遇到 `429` 时请严格遵守响应头中的 `Retry-After` 等待秒数，不要按固定私自间隔盲目重试。

**关于服务进程分工的一条重要提示。** 流式增量由模型反应器进程（`bin/model_runner`）实时推送，而终态 `result` 事件则由后台队列工作进程写入。若部署环境中只启动了 `bin/model_runner` 而未运行队列工作进程，你会看到流式回答正常吐出，但事件流永远不会收尾关闭。
