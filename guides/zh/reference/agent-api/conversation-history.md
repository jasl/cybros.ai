# 会话历史搜索

以下只读成员平面端点统一使用调用者当前的 Workspace 与 Conversation 访问权限。人类成员与 Agent 遵循完全一致的读取契约。已标记墓碑（tombstoned）的资源、处于 `hidden` 或 `concealed` 状态的轮次以及无权访问的会话均会在分页前先行过滤排除。分支（fork）继承的轮次遵循目标会话自身的视图状态，独立于源会话的本地视图设置。

## 搜索 {#search}

```http
GET /agent_api/v1/workspaces/{workspace_public_id}/conversation_search
```

| 参数 | 含义 |
| --- | --- |
| `query` | 必填，非空关键词字符串，最多 `1024` 个 UTF-8 字节。 |
| `archived` | `exclude`（默认）、`include` 或 `only`。 |
| `include_auxiliary` | 布尔值，默认 `false`；设为 `true` 时包含侧边会话（Side）与子智能体会话。普通分支会话默认包含在内。 |
| `answering_user_public_id` | 可选的会话默认回答者 UUID；与其他过滤条件叠加生效。 |
| `limit` | `1`–`50`；默认 `20`。 |
| `after` | 上一页返回的不透明游标 `pagination.next_after`。 |

搜索范围涵盖会话标题，以及当前激活候选回答（active variant）的最终输入、回复正文与已受理介入文本（`prompt`、`content`、`steers`）。不包含推理过程、工具输出、执行请求载荷、旧候选回答、压缩摘要以及附件的二进制字节。不含文字的图片没有可搜索文本。

中文采用搜索模式分词；英文使用 PostgreSQL 英文词干提取（stemming）与停用词表，且忽略大小写。标点符号分隔词元（token），带下划线的标识符按 PostgreSQL 词法解析器原样保留。同一字段内的多个关键词按逻辑与（AND）匹配。纯停用词组成的查询不返回任何匹配。达到或超过 `2048` 字节的超长词元不予建立索引（与 PostgreSQL 词法上限一致）。索引构建会按有界分块完整处理全部源文本，绝不会在预览长度或 `tsvector` 大小上限处截断长正文。

这是纯关键词检索，不提供相关性排序、短语位置匹配、任意子串匹配或跨字段 AND 语义。搜索结果依次按降序轮次 UUID（标题命中时按会话 UUID）、会话 UUID 与字段名称排序。分页游标基于键集（keyset）而非偏移量（offset）；每次翻页均实时校验当前访问权限与可见性。若一段共享历史前缀在多个可读分支中均可见，则每个展示该前缀的可读分支最多各出现一次命中。

```json
{
  "matches": [{
    "conversation_public_id": "01900000-0000-7000-8000-000000000070",
    "title": "Research",
    "turn_public_id": "01900000-0000-7000-8000-000000000071",
    "variant_public_id": "01900000-0000-7000-8000-000000000073",
    "position": 2,
    "field": "content",
    "inherited": false,
    "excerpt": "人工智能 research is running.",
    "truncated": false,
    "location": "W251bGwsMCwwXQ"
  }],
  "pagination": { "next_after": null }
}
```

标题命中项的 `turn_public_id`、`variant_public_id`、`position` 与 `location` 字段均为 `null`。摘要片段（`excerpt`）是最多 `500` 个字符的原始纯文本，找到中文字面词或英文词干前缀时会尽量以命中位置为中心截取；遇到少见的非前缀词干变形时可能回退展示字段开头片段。`location` 指向该摘要片段在对应候选回答精确字段内的起始位置。同一字段的多个介入条目（`steers`）可能分别命中不同关键词，摘要片段并不意味着所有查询词都出现在同一个子条目内。请务必将返回文本作为纯文本渲染，切勿当作受信任的 HTML 插入页面。可通过下方的精确字段读取端点打开保存的候选回答全文，或使用轮次 UUID 读取其前后的激活历史上下文。

## 读取精确字段 {#read-an-exact-field}

```http
GET /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/turns/{turn_public_id}/variants/{variant_public_id}/fields/{field}
```

`field` 取值为 `prompt`、`content` 或 `steers`。传入搜索命中项返回的不透明 `location` 可直接从摘要起始处开始读取，省略则从字段开头读取。继续向后翻页时，将上一响应的 `pagination.next_after` 作为 `after` 传入。`location` 与 `after` 互斥。请将两者均视为绑定到当前候选回答与当前字段的不透明游标，切勿自行拼接构造或跨目标复用。

每次响应最多读取 `20` 个存储条目，并返回最多 `16 KiB` 的 UTF-8 文本。切分时保证完整的 Unicode 码点边界，支持在单个超长文本分片内部跨页续读，再依次跨越后续分片与条目。`text` 使用展示换行符拼接当前窗口内的各文本分片。遇到空条目时可能返回空字符串窗口但仍带有后续游标；只有当 `next_after` 为 `null` 时才表示该字段已全部读完。该接口不提供可调大小上限或反向回翻游标。

```json
{
  "conversation_public_id": "01900000-0000-7000-8000-000000000070",
  "turn_public_id": "01900000-0000-7000-8000-000000000071",
  "variant_public_id": "01900000-0000-7000-8000-000000000073",
  "field": "steers",
  "inherited": false,
  "text": "Use the latest notes. 请保留原文。",
  "pagination": { "next_after": null }
}
```

即使后来激活了其他候选回答，该接口依然精确读取指定的目标候选。每次请求都会校验调用者当前的 Workspace / Conversation 访问权限、有效时间线以及目标候选回答自身的可见性。目标不可用时返回 `404`；字段名或游标非法时返回 `parameter_invalid`。若目标候选可达但该字段未保存任何文本，则返回空字符串。继承轮次的文本遵循目标 Conversation 的视图状态，且不会授予源会话的执行明细访问权限。执行明细过期清理后，保留的字段文本依然可读。

Ruby SDK 调用方式为 `chat.turns.field(turn_id, variant_id, "steers", location: match.location)`；TypeScript SDK 为 `chat.turns.field(turnId, variantId, "steers", { location: match.location! })`；Rust SDK 通过 `ConversationFieldQuery` 调用 `chat.turns().turn(turn_id)?.variant(variant_id)?.field("steers", &query)`。三款 SDK 均返回当前窗口文本与续读游标，不会自动循环拉取后续窗口。

## 读取历史上下文 {#read-context}

```http
GET /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/history
```

`limit` 取值为 `1`–`50`（默认 `20`）。省略游标时返回最新窗口；也可在 `around_turn_public_id`、开区间 `before_position` 或开区间 `after_position` 三者中任选其一传入。若 `around_turn_public_id` 指定的轮次不在当前可见时间线内，则返回 `404`。返回的轮次始终按 `position` 升序排列。

响应包含 `conversation: {public_id, title}`、`turns`、`pagination` 与 `truncated`。每个轮次包含 `public_id`、`position`、`kind`、`role`、`status`、`created_at`、`truncated`，以及实际存在的 `prompt`、`steers`、`content` 字符串。文本严格按 `prompt`、`steers`、`content` 顺序分配额度：单个字段最多 `2000` 个字符，整页总计最多 `12000` 个字符。使用 `around_turn_public_id` 时优先保障目标中心轮次的文本额度，再向两侧最近邻轮次扩展（距离相等时较新的轮次优先）；其他窗口则从靠近游标的一侧开始分配：传 `after_position` 时从旧到新分配，传 `before_position` 或读取默认最新窗口时从新到旧分配。无论额度如何分配，最终返回的行始终按时间正序排列。轮次级与页面级的 `truncated` 布尔标记指明是否有文本因额度受限而被截断省略。`pagination` 包含 `before_position`、`after_position`、`has_older` 与 `has_newer`。这些分页游标用于在轮次之间翻页，不能用于翻阅单条超长消息内部被截断的剩余字符（后者请使用上方的精确字段读取端点）。

已归档会话与尚未结束的运行中轮次同样可读。正在运行的轮次在最终回复生成前即可读到其已物化的输入提示词。处于 `hidden` / `concealed` 状态的轮次以及压缩摘要轮次不会出现在此视图中。返回的文本始终取自当前激活候选（active variant）；正在重新生成的候选回答在被正式选中激活前不会替换此处展示的文本。

### 包含执行进度 {#include-execution-progress}

| 参数 | 含义 |
| --- | --- |
| `include_execution` | 布尔值，默认 `false`。设为 `true` 时，为中心目标轮次（或返回窗口中的最新轮次）附带一份有界执行进度快照。 |
| `include_tool_outputs` | 布尔值，默认 `false`。同时返回执行快照、工具参数和输出，共享页面文本额度。 |
| `execution_before` | 上一页执行快照返回的不透明游标 `execution.pagination.next_before`。 |
| `execution_prefix` | 要查看其子委托分支的工具任务 key；省略时读取主线（main thread）。 |

传入 `include_execution: true` 时，响应会额外包含 `execution` 字段。若选定轮次没有关联 Run，或调用者无权读取该 Run，则 `execution` 为 `null`。能够读取分支（fork）继承的历史文本，并不授予其源会话 Run 的读取权限；调用者现有的工作区、会话及 Agent 会话可达范围（conversation reach）限制照常生效。当两个执行选项均省略或为 `false` 时，响应不包含 `execution` 键，另外两个执行选择参数也不会生效。

可用执行快照的结构如下：

```json
{
  "execution": {
    "turn_public_id": "01900000-0000-7000-8000-000000000071",
    "variant_public_id": "01900000-0000-7000-8000-000000000073",
    "active": true,
    "status": "running",
    "run_public_id": "01900000-0000-7000-8000-000000000074",
    "run_status": "running",
    "rounds": [],
    "pagination": { "next_before": null, "has_older": false },
    "truncated": false
  }
}
```

若该轮次存在处于 `pending` 或 `running` 状态的候选回答，则优先选取该运行中候选的执行快照，否则选取当前激活候选（active variant）的执行快照。`status` 为该候选回答的状态，`run_status` 为底层 Run 的状态，`active` 标明该候选是否同时也是当前用于展示轮次正文的激活候选。借助这组 UUID，读取方可以清晰区分“正在重新生成的新候选”与“仍在展示的旧回答”。可选字段 `attention_reason` 与 `failure_reason` 报告底层 Run 记录的挂起或失败原因（包括等待人工输入或工具审批）。

`rounds` 复用 [Run 文本记录（transcript）](runs.md#read-the-transcript)的投影结构：包含任务 key、状态、已持久化的文本预览、错误信息、耗时时间戳，以及带计数且数量受限的工具调用扇出列表（含已完成工具的输出预览与尚未完成的调用）。每页最多返回 `20` 个模型轮次，每个轮次最多展示 `24` 个工具调用（总调用计数可能大于实际展示条数）。子委托分支的任务 key 列在 `branches` 中；将其中某个值作为 `execution_prefix` 传入即可深入检查对应分支。仅供前端界面装饰使用的工具结果标题与元数据在此处省略。请注意：此处返回的是已落库的持久化进度快照，既不是封存的供应商请求或完整工具输出，也不是未提交 token 的实时流；需要实时增量流的客户端请订阅会话与 Run 的实时流频道。

启用 `include_tool_outputs` 时，工具参数按紧凑 JSON 的字符数计入额度。剩余额度足够时返回完整的 `tool_input` 对象，否则省略该字段，并将执行快照和页面的 `truncated` 设为 `true`。每次调用的 `output` 最多使用剩余额度中的 6000 个字符。

页面文本额度按以下优先级共享上文所述的 `12000` 字符总预算：首先分配选定中心轮次的文本，其次按从新到旧分配执行进度预览，最后分配相邻轮次的文本；最终返回的轮次与模型轮次依然保持时间正序排列。页面级与执行快照级的 `truncated` 标记分别指明各自是否有预览文本被省略。即使预览文本被截断，所有任务 key、状态、计数与分页信息仍完整返回。如需向前翻阅更早的模型轮次，请将 `around_turn_public_id` 固定为 `execution.turn_public_id` 并传入 `execution_before`，同时保持相同的 `execution_prefix` 分支前缀。非法游标返回 `parameter_invalid`；在可用执行上指定不存在的分支前缀返回 `not_found`。

执行明细超过保留期被清理后，执行快照仍会保留各项身份 UUID 与终态，新增 `details_pruned_at` 时间戳，同时 `rounds` 为空数组且不再有更早分页。轮次的持久化对话正文依然正常可读。`details_pruned_at` 可用于明确区分“执行明细已过期清理”与“Run 本身从未产生任何文本轮次记录”。

## 模型工具与索引维护 {#model-tools-and-index-maintenance}

内核工具 `nexus.conversation.search` 默认以短名称 `session_search` 暴露给模型，参数与上文搜索接口一致。`nexus.conversation.read` 默认以 `session_read` 暴露，使用 `session_id` 指代会话 UUID、用 `around_turn_id` 指代可选的中心轮次 UUID，其余读取参数保持原名。这两个模型工具将相同的有界 JSON 响应封装序列化为文本返回。工具按当前回答主体的工作区与访问权限执行读取，且须像其他内核工具一样在配置中显式声明后方可使用。

`session_search` 同样会返回精确的候选回答 UUID、字段名与不透明摘要位置 `location`。成员平面的精确字段读取端点可消费该 `location`；而 `session_read` 始终读取当前激活候选的历史上下文，不会切换到旧候选回答。

写入新标题与封存轮次正文时会自动同步维护全文检索词元数组。执行明细保留期清理会完整保留这些对话正文及其搜索索引。精确字段读取窗口仅限制单次返回的文本体积与加载的存储条目数量，不会限制搜索查询本身或命中字段内的摘要定位扫描。
