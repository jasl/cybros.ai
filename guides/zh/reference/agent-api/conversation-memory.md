---
title: "会话记忆"
description: "将记忆集合绑定到会话、检查实际生效的集合身份，并对记忆文档执行带条件校验的增删改查。"
---

# 会话记忆

会话通过具名绑定（named bindings）从[记忆集合（memory collections）](memory-collections.md)中选取文档。记忆路径格式为 `binding-name/document-name`，指向数据库中的持久化文本行，绝非 Runner 本地文件系统中的文件。内核会将可读的普通记忆文档组装进提示词的 `memory` 块，并将同一组数据源暴露给模型的记忆读写工具。

绑定只是引用关系：修改或删除会话上的绑定不会删除外部记忆集合本身，且建立绑定不会凭空赋予调用者超出源集合本身的额外访问权限。记忆集合自身的元数据与生命周期通过独立的[记忆集合资源](memory-collections.md)管理，与消费它的具体会话解耦。

## 路由 {#routes}

```http
GET  /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/memory
POST /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/memory
POST /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/memory/show
POST /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/memory/grep
POST /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/memory/edit
POST /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/memory/delete
POST /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/memory_context
```

## 替换绑定 {#replace-bindings}

### 端点 {#endpoint}

`POST …/memory_context`。

### 请求 {#request}

发送 `{memory_context: null}` 恢复默认绑定，发送 `{memory_context: {bindings: []}}` 禁用会话记忆，或发送完整的[命名绑定配置](#named-bindings)。替换操作为全量覆盖；省略字段不会将其重置。

### 响应 {#response}

返回 `200 {conversation: …}`。替换成功会推进会话的 `context_revision`。

### 状态码 {#status-codes}

缺少 `memory_context` 参数返回 `400 parameter_missing`；绑定配置不合法返回 `422 validation_failed`。详见[限额与状态码](#bounds-and-status-codes)。

## 列出文档并查看绑定 {#list-documents-and-inspect-bindings}

### 端点 {#endpoint-1}

`GET …/memory`。

### 请求 {#request-1}

可选查询参数 `memory[speaker_public_id]` 用于为相对 `Speaker` 数据源指定发言人主体。无需传入文档路径。

### 响应 {#response-1}

返回 `200`，包含两个顶层字段：

- `memory`：不含正文的文档摘要列表，每项包含 `path`、`collection_public_id`、`public_id`、`lock_version`、`bytesize`、`description` 与 `written_at`。
- `memory_context`：实际生效的绑定详情列表，每项包含 `name`、原始 `source`、实际生效的 `access`、推导出的 `scope`、`collection_public_id`、`owner_public_id`、`speaker_public_id` 以及集合状态 `state`（`active`、`archived`、`deleted` 或 `unallocated`）。

尚未分配实体集合的相对数据源其 `collection_public_id` 可能为 `null`。完全相同的管理投影也会以 `effective_memory_context` 字段出现在会话详情对象上，使调用者即使在目标绑定下尚无任何文档时，也能在发起条件创建前获知目标集合的 `collection_public_id`。`written_at` 反映文本内容本身的写入时间（包括分支会话共享不可变文本时的原始写入时间）。

### 状态码 {#status-codes-1}

当工作区启用了外部记忆提供方覆盖时返回 `409 memory_overridden`。详见[限额与状态码](#bounds-and-status-codes)。

## 读取文档 {#show-a-document}

### 端点 {#endpoint-2}

`POST …/memory/show`。

### 请求 {#request-2}

```json
{"memory":{"path":"conversation/plan.md"}}
```

可选参数 `memory.speaker_public_id` 用于指定相对 `Speaker` 数据源的发言人主体。本页所有涉及具体文档的操作均通过请求体传递 `path`。

### 响应 {#response-2}

返回 `200 {memory: …}`，在列表项字段基础上增加完整正文 `content`。

### 状态码 {#status-codes-2}

路径不存在时返回 `404 memory_not_found`。详见[限额与状态码](#bounds-and-status-codes)。

## 写入文档 {#write-a-document}

### 端点 {#endpoint-3}

`POST …/memory`。

### 请求 {#request-3}

```json
{"memory":{"path":"conversation/plan.md","content":"The whole document","expected_collection_public_id":"01900000-0000-7000-8000-000000000073","expected_public_id":null,"expected_lock_version":null}}
```

必须一并传入三项原始[并发校验条件](#conditional-writes)。可选参数 `speaker_public_id` 用于指定相对 `Speaker` 数据源；写入技能文档（`skills/<name>`）时还必须提供 `description`。

### 响应 {#response-3}

返回 `201 {memory: …}`，包含写入后的完整当前文档对象。

### 状态码 {#status-codes-3}

目标集合或文档版本已发生变化时返回 `409 stale_object`。详见[限额与状态码](#bounds-and-status-codes)。

## 编辑文档 {#edit-a-document}

### 端点 {#endpoint-4}

`POST …/memory/edit`。

### 请求 {#request-4}

`memory` 对象包含 `path`、`old_text`、`new_text`、三个非空的并发校验条件以及可选的 `speaker_public_id`。`old_text` 在原文档中必须且只能精确出现一次。系统会先校验文档版本是否过期，再执行文本匹配替换。

### 响应 {#response-4}

返回 `200 {memory: …}`，包含编辑后的完整当前文档对象。

### 状态码 {#status-codes-4}

空的 `old_text` 返回 `422 memory_edit_invalid`；零次匹配或多处匹配分别返回 `422 memory_edit_not_found` 或 `memory_edit_ambiguous`。详见[限额与状态码](#bounds-and-status-codes)。

## 删除文档 {#delete-a-document}

### 端点 {#endpoint-5}

`POST …/memory/delete`。

### 请求 {#request-5}

`memory` 对象包含 `path`、三个非空的并发校验条件以及可选的 `speaker_public_id`。

### 响应 {#response-5}

返回 `204`。文档级操作不设回收站，也不提供历史版本浏览器。

### 状态码 {#status-codes-5}

目标集合或文档版本已发生变化时返回 `409 stale_object`。详见[限额与状态码](#bounds-and-status-codes)。

## 搜索文档 {#search-documents}

### 端点 {#endpoint-6}

`POST …/memory/grep`。

### 请求 {#request-6}

```json
{"memory":{"pattern":"deadline","path":"knowledge/","ignore_case":true,"limit":100}}
```

可选参数 `speaker_public_id` 用于指定相对 `Speaker` 数据源；`path` 为可选的路径前缀过滤。搜索使用受计算预算保护的正则表达式；`limit` 默认为 `100`，允许范围为 `1`–`500`。

### 响应 {#response-6}

返回 `200 {matches: [{path, line_number, text}], truncated}`，按逻辑路径与行号升序排列。单行返回文本最多截取 `500` 个字符。

### 状态码 {#status-codes-6}

非法正则表达式或超出正则匹配开销预算时，分别返回 `422 memory_pattern_invalid` 或 `memory_pattern_too_costly`。详见[限额与状态码](#bounds-and-status-codes)。

## 命名绑定 {#named-bindings}

`memory_context: null` 选用当前适用的默认绑定集合；`{"bindings": []}` 禁用记忆。每一条显式绑定均包含唯一的绑定名 `name`、访问模式 `access`（`read` 或 `read_write`），以及且仅有一种 `source` 数据源形式：

```json
{"memory_context":{"bindings":[
  {"name":"conversation","source":{"scope":"conversation"},"access":"read_write"},
  {"name":"group","source":{"scope":"conversation","conversation_public_id":"01900000-0000-7000-8000-000000000072"},"access":"read"},
  {"name":"knowledge","source":{"collection_public_id":"01900000-0000-7000-8000-000000000073"},"access":"read"}
]}}
```

可在创建会话或调用替换绑定接口时使用上述配置结构。可选字段 `mode` 控制非技能文档进入组装提示词的方式：`"full"`（默认值）在 `16 KiB` 预算内注入最新文档正文；`"index"` 仅注入按路径排序的逻辑路径与字节数目录，使正文按需通过 `memory_read` 加载。

相对作用域（scope）数据源按上下文自动解析默认集合；精确数据源直接指定某个集合的 `collection_public_id`。绑定名须匹配正则 `[a-z][a-z0-9_-]{0,31}`，最多允许配置 `16` 条绑定。非空绑定列表并不强制要求包含 `conversation` 根。保留名称固定保有其所有权语义：`conversation` 绑定名必须指向当前 Conversation 自身的集合，`agent` 必须指向当前会话的回答者，其余自然根名称也必须指向各自对应的所有者。使用自定义别名绝不会改变底层数据源的作用域或权限校验规则。

| 相对数据源（`scope`） | 默认所有者 |
| --- | --- |
| `conversation` | 当前 Conversation；使用其他自定义绑定名时可指定同一 Workspace 内的另一个可见 Conversation。 |
| `workspace` | 当前 Workspace。 |
| `agent` | 当前回答者 Agent（跨其参与的所有会话与工作区共享）。 |
| `speaker` | 当前回答者 Agent 与所选 `Speaker` 的组合对。 |
| `user` | 当前操作的人类成员（须显式绑定；Agent 绝不会通过其人类负责人解析此根路径）。 |

常规默认绑定包含当前适用的 `conversation`、`workspace`、`agent` 与 `speaker`。两位不同 Agent 与同一位 `Speaker` 对话时各自拥有独立的 Speaker 记忆集合；同一位 Agent 与两位不同 `Speaker` 对话时同样彼此隔离。

显式指定的数据源在配置写入时以及新执行选取数据源时都必须处于可用且已授权状态。`workspace` 与 `conversation` 数据源必须位于当前 Workspace 内；`agent` 集合必须归属当前回答者；`speaker` 集合还必须同时匹配所选的发言人主体。回答者档案声明的 [`memory_context_limit`](profile-configuration.md#memory-limits-and-conversation-reach) 会进一步收窄允许绑定的数据源范围与读写权限。仅限当前会话（conversation-only）的记忆限制校验的是集合的真实底层归属，因此无论是改用别名还是直接传集合 UUID 都无法绕过限制。

### 发言人（Speaker）选择 {#speaker-selection}

相对 `Speaker` 数据源内部可直接固定携带 `speaker_public_id`；未固定时，普通新执行会自动使用触发该轮输入的实际 `Speaker`。管理接口绝不会从最近一轮对话历史去猜测发言人主体。

本页所有记忆接口均接受可选的 `memory.speaker_public_id`（`GET` 接口使用查询参数 `memory[speaker_public_id]`），用于在本次请求中将未固定主体的相对 `Speaker` 根解析到当前操作 Agent 在同一 Account 下控制的某个现有外部渠道 `Speaker`。已在绑定中显式固定主体的条目保持不变，各项权限限制照常生效，且传入该选择器不会持久化修改会话配置或 `Speaker` 记录。

```json
{"memory":{"path":"speaker/preferences.md","speaker_public_id":"019a3333-4444-7555-8666-777788889999"}}
```

尚未分配的默认 `Speaker` 集合可通过已授权的 [Agent 记忆集合创建接口](memory-collections.md#create-a-collection)显式预先初始化；读取、列表与预览操作绝不会隐式自动创建集合。已被删除的默认集合无法重新创建。

## 条件写入 {#conditional-writes}

每一次写入、编辑与删除操作都必须显式携带 `expected_collection_public_id`、`expected_public_id` 与 `expected_lock_version`。新建尚不存在的路径时，从绑定详情投影中取出目标集合的 `collection_public_id`，并将两个文档级期望条件均设为 `null`。更新或删除已有文档时，则传入此前通过读取或列表接口拿到的原始集合 UUID、文档 UUID 与 `lock_version`。

服务端会在事务写入边界内部重新核对会话绑定：如果该绑定名此时已经改指另一个集合，接口会直接返回 `409 stale_object` 且对新旧两个集合均不做任何改动。文档在此期间被删除重建或版本号已推进同样会被拒绝。缺失或格式非法的条件参数返回 `400 parameter_missing` 或 `parameter_invalid`。

遇到冲突时切勿盲目读取最新版本号后自动重放旧修改提案。共享的版本推进与分支语义详见[记忆集合文档条件写入契约](memory-collections.md#conditional-writes)。面向模型的记忆工具不提供这套 HTTP 级 CAS 乐观锁语义。

## 捕获与生命周期 {#captures-and-lifecycle}

新执行在选取记忆源时，会将解析出的集合 UUID、所有者/主体、访问权限上限以及编写的原始绑定一并捕获冻结在 Run 与回复 Variant 上。每条捕获绑定包含编写时的 `name`、`source` 与 `access`，以及记录具体实体的 `capture` 对象（含 `collection_public_id`、`owner_public_id`、`scope` 与 `speaker_public_id`）。请注意：捕获冻结的是集合身份指针，既不是永久豁免鉴权的通行证，也不是锁死当刻文本的静态内容快照。

修改会话绑定仅影响未来的新执行选取。已经在运行中的执行、普通重新生成、任务重试以及内核完成回执邮件（即使续接创建了新的 Run）均继续沿用最初捕获的集合身份；只有显式传入新配置声明的操作才会重新解析选取。已经封存的模型请求直接复用已封存字节；而后续运行中的记忆工具读取则会访问所捕获集合的**当前最新文本内容**，并实时校验其当前权限与存活状态。

发起新的跨会话 `send` 或 `spawn` 时，相对 `conversation` 与 `agent` 数据源跟随接收方解析；相对 `speaker` 数据源保留原发言人主体并与接收方回答者组合；精确 UUID 数据源保留原集合 UUID 并校验接收方是否具备访问权限，收发双方的记忆限制同时生效。定时任务（Schedule）派发子会话时会将父会话当前的绑定选择复制给子会话，并在子会话首次物化时完成捕获。

归档（Archive）某个记忆集合会使其对新旧所有执行立即变为只读；取消归档（Restore）沿用原集合 UUID，但不会把原本就以只读方式捕获的绑定拓宽为可写。删除（Delete）某个记忆集合会立即关闭后续对其内容的访问，但不会取消正在运行的执行或阻断完成回执投递：已不可用的捕获数据源会自动从聚合列表读取与提示词注入中消失，而按显式路径点名访问它则会返回 `memory_scope_unavailable`——系统绝不会悄悄替换成另一个默认集合或同名集合。已被删除的自动默认集合不会阻塞普通对话运行；但显式指向不可用集合的新配置选择会被直接拒绝。

会话自身的归档与之独立：对已归档会话调用本页的 HTTP 记忆管理写接口会返回 `409 conversation_archived`，而已受理的执行仍可按既有生命周期规则完成运行中的记忆写入（当然仍无法绕过底层记忆集合自身的归档/删除限制）。通过当前会话路径成功写入文档只会推进当前宿主会话的 `context_revision`；通过其他途径修改共享集合不会跨会话广播递增版本号。

## 分支（Forks） {#forks}

创建分支（fork）时，系统会在既有复制配额内复制源会话自有的记忆集合与文档指针，为子会话分配全新的集合 UUID 以保证后续写入彼此独立，同时在底层共享不可变的文本存储块。集合的已归档状态会一并保留；已删除的默认集合仅复制其墓碑标记以防重生，其余已删除集合则直接省略。指向源会话自有集合的选择器会自动重映射到子会话的新集合，而指向外部共享集合的绑定继续指向原外部集合。删除父会话不会抹除分支子会话已独立持有的文档内容指针。

## 技能（Skills） {#skills}

位于 User、Agent、Speaker 或 Workspace 记忆集合内、路径形如 `skills/<name>` 的文档即为数据库技能（skill）；系统拒绝在 Conversation 自有集合下创建技能文档。技能文档必须填写 `description`，它们不会参与常规的提示词 `memory` 块全文注入，但仍可通过记忆检索与读取接口查看，且不允许模型通过记忆修改工具直接编写或篡改。

技能同名去重与优先级从高到低依次为：Agent 宣告的内置文档、Agent 集合、Workspace 集合、Speaker 集合，最后是显式选中的人类成员 User 集合；同一作用域层级内按绑定声明顺序优先，指向同一底层文档身份的重复项只收录一次。数据库技能同样受当前会话有效绑定与执行记忆上限约束。执行启动选定技能目录时即锁定具体的集合与文档身份，因此中途删除某个高优先级技能文档不会导致后续加载滑向另一个同名文档。

## 工具提供方覆盖 {#provider-overrides}

当 Workspace 启用了外部工具提供方对 `nexus.memory` 的覆盖时，常规的会话记忆 HTTP 读写接口均会拒绝并返回 `409 memory_overridden`，同时内核停止在提示词组装中自动注入记忆块。模型的六个记忆工具对相对作用域数据源改走外部提供方的作用域协议；而精确集合 UUID 数据源无法映射为外部提供方作用域：新执行选取时会拒绝并返回 `memory_collection_provider_unsupported`，已捕获的显式集合操作也会在派发前直接拒绝。续接执行与回执邮件依然保留最初捕获的配置记录。一旦清除工作区覆盖开关，若原先捕获的内核集合仍然可用则会无缝恢复使用，系统绝不会另行分配替代集合。

按具体路径读取具名数据库技能保留内核特例通道；不带限定路径的列表枚举则仍会被覆盖拦截。直接通过记忆集合 UUID 内容接口访问同样不能绕过所在 Workspace 的覆盖限制；而 User、Agent 与 Speaker 级自有集合的独立管理接口则不受特定 Workspace 覆盖开关影响。

## 限额与状态码 {#bounds-and-status-codes}

提示词记忆块注入受既有字节预算限制，按文档写入时间从新到旧装入，并在估算预览中上报因超限而省略的文档数量。每个记忆集合最多允许存放 `64` 篇文档，单篇文档上限为 `64 KiB`（各集合独立配额，不在同一所有者的多个集合间合并扣减）。

除适用[记忆集合通用状态码](memory-collections.md#common-status-codes)外，对已归档宿主会话发起写入返回 `409 conversation_archived`，所选数据源不可用返回 `422 memory_scope_unavailable`，绑定配置无效返回 `422 validation_failed`，对只读绑定发起修改返回 `403 memory_read_only`。所有被拒绝的操作均不会改动任何文档内容或推进 `context_revision`。
