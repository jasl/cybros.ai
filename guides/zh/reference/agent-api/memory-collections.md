---
title: "记忆集合（MemoryCollections）"
description: "持有、发现并管理持久化记忆集合与带版本条件的文档写入。"
---

# 记忆集合（Memory collections）

成员平面 API 公开了用于承载记忆文档的记忆集合（MemoryCollection）。每个集合的 UUID 永久稳定，其名称与描述为可选标签。单个用户（User）、工作区（Workspace）或会话（Conversation）均可拥有多个记忆集合；归属 Agent 的发言人集合（Speaker collection）还会额外绑定一位具体发言人。集合的所有权与绑定的发言人在创建后均不可更改。

记忆集合独立于使用它们的会话而存在：移除会话上的记忆绑定不会删除底层集合本身；集合始终遵循其自身所有者的生命周期与访问控制规则，绑定关系也不会额外放大访问权限。

## 路由 {#routes}

```http
GET /agent_api/v1/memory_collections
GET /agent_api/v1/profile/memory_collections
POST /agent_api/v1/profile/memory_collections
GET /agent_api/v1/profile/agents/{name}/memory_collections
POST /agent_api/v1/profile/agents/{name}/memory_collections
GET /agent_api/v1/workspaces/{workspace_public_id}/memory_collections
POST /agent_api/v1/workspaces/{workspace_public_id}/memory_collections
GET /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/memory_collections
POST /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/memory_collections
GET /agent_api/v1/memory_collections/{public_id}
PATCH /agent_api/v1/memory_collections/{public_id}
POST /agent_api/v1/memory_collections/{public_id}/archive
POST /agent_api/v1/memory_collections/{public_id}/restore
DELETE /agent_api/v1/memory_collections/{public_id}
GET /agent_api/v1/memory_collections/{public_id}/documents
POST /agent_api/v1/memory_collections/{public_id}/documents
POST /agent_api/v1/memory_collections/{public_id}/documents/show
POST /agent_api/v1/memory_collections/{public_id}/documents/edit
POST /agent_api/v1/memory_collections/{public_id}/documents/delete
POST /agent_api/v1/memory_collections/{public_id}/documents/grep
```

## 列出集合 {#list-collections}

### 端点 {#endpoint}

全局路径或“路由”一节中任一所有者路径下的 `GET …/memory_collections`。

### 请求 {#request}

列表支持常规的 `after` 与 `limit` 分页参数。所有者维度下的列表可传 `default=true` 筛选默认集合：配合 `speaker_public_id` 可筛选特定 Agent/Speaker 组合的默认集合，省略 `speaker_public_id` 则筛选该所有者自身的默认集合。列表查询绝不会隐式分配新集合。

### 响应 {#response}

返回 `200 {memory_collections: […], pagination: {next_after}}`，元素采用[集合元数据表示结构](#collection-metadata)。全局列表与单条详情共享同一套授权可见范围；已删除的集合不会出现在结果中。

### 状态码 {#status-codes}

所有者不存在或不可访问时返回 `404 not_found`。详见[通用状态码](#common-status-codes)。

## 创建集合 {#create-a-collection}

### 端点 {#endpoint-1}

“路由”一节中目标所有者路径下的 `POST …/memory_collections`。

### 请求 {#request-1}

```json
{"memory_collection":{"name":"Project knowledge","description":"Maintained release notes"}}
```

常规创建生成的是非默认集合。若要创建 Agent/Speaker 集合，请在对应 Agent 所有者端点下传入 `speaker_public_id`。显式传入 `default: true` 可为尚未分配默认集合的 Agent/Speaker 组合初始化默认集合，但无法替换已被删除的默认集合。用户、工作区与会话的默认集合均在其所有者创建时一并建立；任何读取或预览操作绝不会隐式分配默认集合。

### 响应 {#response-1}

新建成功返回 `201 {memory_collection: …}`。针对同一 Agent/Speaker 组合重复发起显式默认集合初始化时，若其默认集合仍存活，会以 `200` 返回该现有默认集合。

### 状态码 {#status-codes-1}

管理权限不足返回 `403 not_authorized`；默认集合已被删除或所请求的发言人/默认集合操作不可用时返回 `422 memory_scope_unavailable`。详见[通用状态码](#common-status-codes)。

## 查看集合详情 {#show-a-collection}

### 端点 {#endpoint-2}

`GET …/memory_collections/{public_id}`。

### 请求 {#request-2}

集合 UUID 位于 URL 路径中，无需请求体。

### 响应 {#response-2}

返回 `200 {memory_collection: …}`，采用[集合元数据表示结构](#collection-metadata)。

### 状态码 {#status-codes-2}

集合不存在或无权访问返回 `404 not_found`。详见[通用状态码](#common-status-codes)。

## 更新集合元数据 {#update-collection-metadata}

### 端点 {#endpoint-3}

`PATCH …/memory_collections/{public_id}`。

### 请求 {#request-3}

```json
{"memory_collection":{"name":"Release knowledge","lock_version":2}}
```

传入读取到的集合原始 `lock_version` 以及需要修改的 `name` 或 `description` 字段。集合所有权与关联发言人不可更改。

### 响应 {#response-3}

返回 `200 {memory_collection: …}`，携带更新后的元数据与最新版本号。

### 状态码 {#status-codes-3}

版本号过期返回 `409 stale_object`；标签校验不通过返回 `422 validation_failed`。详见[通用状态码](#common-status-codes)。

## 归档集合 {#archive-a-collection}

### 端点 {#endpoint-4}

`POST …/memory_collections/{public_id}/archive`。

### 请求 {#request-4}

`{memory_collection: {lock_version: …}}`，携带集合的原始版本号。

### 响应 {#response-4}

返回 `200 {memory_collection: …}`。集合内所有内容路径即刻变为只读。

### 状态码 {#status-codes-4}

版本号过期返回 `409 stale_object`。详见[通用状态码](#common-status-codes)。

## 恢复集合 {#restore-a-collection}

### 端点 {#endpoint-5}

`POST …/memory_collections/{public_id}/restore`。

### 请求 {#request-5}

`{memory_collection: {lock_version: …}}`，携带集合的原始版本号。

### 响应 {#response-5}

返回 `200 {memory_collection: …}`。同一 UUID 重新恢复为活跃状态。

### 状态码 {#status-codes-5}

版本号过期返回 `409 stale_object`。详见[通用状态码](#common-status-codes)。

## 删除集合 {#delete-a-collection}

### 端点 {#endpoint-6}

`DELETE …/memory_collections/{public_id}`。

### 请求 {#request-6}

`{memory_collection: {lock_version: …}}`，携带集合的原始版本号。

### 响应 {#response-6}

返回 `204`。内核内容访问即刻关闭，底层文档清理以有界批次异步推进。

### 状态码 {#status-codes-6}

版本号过期返回 `409 stale_object`。详见[通用状态码](#common-status-codes)。

## 列出集合内文档 {#list-documents}

### 端点 {#endpoint-7}

`GET …/memory_collections/{public_id}/documents`。

### 请求 {#request-7}

URL 已锁定目标集合，无需请求体。

### 响应 {#response-7}

返回 `200 {memory: [{path, collection_public_id, public_id, lock_version, bytesize, description, written_at}]}`。`written_at` 表示当前文本写入时间；普通文档的 `description` 为 `null`。

### 状态码 {#status-codes-7}

若所属工作区启用了外部记忆工具提供方覆盖，则返回 `409 memory_overridden`。详见[通用状态码](#common-status-codes)。

## 读取单篇文档 {#show-a-document}

### 端点 {#endpoint-8}

`POST …/memory_collections/{public_id}/documents/show`。

### 请求 {#request-8}

`{memory: {path: "notes.md"}}`，传入集合内的相对路径。

### 响应 {#response-8}

返回 `200 {memory: …}`，在列表条目字段基础上增加完整正文 `content`。

### 状态码 {#status-codes-8}

文档不存在返回 `404 memory_not_found`。详见[通用状态码](#common-status-codes)。

## 写入文档 {#write-a-document}

### 端点 {#endpoint-9}

`POST …/memory_collections/{public_id}/documents`。

### 请求 {#request-9}

```json
{"memory":{"path":"notes.md","content":"The release uses a blue marker.","expected_public_id":null,"expected_lock_version":null}}
```

以完整文本全量替换目标文档。请附带观测到的原始文档[版本条件](#conditional-writes)；若写入技能文档还必须提供 `description`。

### 响应 {#response-9}

返回 `201 {memory: …}`，包含完整的当前文档。

### 状态码 {#status-codes-9}

针对已存在路径发起空路径新建，或目标文档已被并发修改时，返回 `409 stale_object`。详见[通用状态码](#common-status-codes)。

## 局部编辑文档 {#edit-a-document}

### 端点 {#endpoint-10}

`POST …/memory_collections/{public_id}/documents/edit`。

### 请求 {#request-10}

`memory` 包含 `path`、`old_text`、`new_text` 以及两个非空的文档版本条件。`old_text` 在原文档中必须恰好精确出现一次。

### 响应 {#response-10}

返回 `200 {memory: …}`，包含更新后的完整当前文档。

### 状态码 {#status-codes-10}

`old_text` 为空返回 `422 memory_edit_invalid`；匹配零次或多次分别返回 `422 memory_edit_not_found` 或 `memory_edit_ambiguous`。详见[通用状态码](#common-status-codes)。

## 删除单篇文档 {#delete-a-document}

### 端点 {#endpoint-11}

`POST …/memory_collections/{public_id}/documents/delete`。

### 请求 {#request-11}

`memory` 包含 `path` 以及两个非空的文档版本条件。

### 响应 {#response-11}

返回 `204`。

### 状态码 {#status-codes-11}

文档已被删除、重建或修改时返回 `409 stale_object`。详见[通用状态码](#common-status-codes)。

## 搜索集合内文档 {#search-documents}

### 端点 {#endpoint-12}

`POST …/memory_collections/{public_id}/documents/grep`。

### 请求 {#request-12}

`{memory: {pattern, path?, ignore_case?, limit?}}`。可选参数 `path` 为路径前缀。搜索采用有界正则表达式，`limit` 默认为 `100`，允许范围为 `1`–`500`。

### 响应 {#response-12}

返回 `200 {matches: [{path, line_number, text}], truncated}`。返回的单行文本最多截断为 500 个字符。

### 状态码 {#status-codes-12}

正则表达式语法非法或超出求值预算分别返回 `422 memory_pattern_invalid` 或 `memory_pattern_too_costly`。详见[通用状态码](#common-status-codes)。

## 集合元数据 {#collection-metadata}

集合对象包含：`public_id`、`name`、`description`、`scope`、`owner_public_id`、可空 `speaker_public_id`、`is_default`、`archived_at`、`lock_version`、`created_at`、`updated_at`、`writable` 与 `manageable`。`scope` 由所有者类型自动派生，所有外部身份均采用公开 UUID。

集合名称不要求唯一。`name` 最长 128 个字符，`description` 最长 1024 个字符；两者均可为 `null`。

## 集合生命周期 {#collection-lifecycle}

| 状态或命令 | 效果 |
| --- | --- |
| 活跃（Active） | 读取与写入均受所有者当前权限约束。 |
| 归档（Archive） | 所有内容路径立即变为只读（包括已被在途执行捕获的集合），但不会取消正在运行的工作。 |
| 恢复（Restore） | 同一 UUID 重新恢复活跃状态；原本配置为只读的会话绑定仍保持只读。 |
| 删除（Delete） | 后续内核内容访问立即关闭，文档清理以有界批次异步执行；不会中止正在使用该集合的在途执行。 |

删除是不可逆终态。已删除的默认集合保留其墓碑身份，绝不会被系统静默重建；如有需要，请显式创建并绑定一个新的非默认集合。删除集合不会撤回此前已被读取的字节、已封存的模型请求、已保留的历史回答或外部独立副本。

## 权限矩阵 {#authorization}

| 集合所有者 | 读取与文档内容写入 | 元数据修改与生命周期管理 |
| --- | --- | --- |
| 工作区（Workspace） | 遵循现有的工作区数据访问、写入权限与专属围栏规则 | 活跃的人类工作区所有者（Owner） |
| 会话（Conversation） | 遵循现有的会话与工作区访问控制；写入要求会话完整权限及可写工作区 | 同样要求会话完整权限及可写工作区 |
| 人类（Human） | 该人类本人 | 该人类本人 |
| Agent（含其名下 Speaker 集合） | 该 Agent 本身或其获授权的命名定义声明方应用 | 同一 Agent 本身或其声明方应用 |

人类负责人或账户管理员不会凭其管理角色自动获得 Agent 私有记忆或发言人记忆的内容访问权。单个会话内获准的记忆上下文视图也不会授予全局集合管理权。Agent 执行期的 `memory_context_limit` 持续约束执行过程及会话记忆接口的访问范围；而本页的集合资源面向的是所有者自身的直接管理。

即使所属会话已归档，只要所在工作区及会话访问权限仍然允许，依然可以直接通过集合接口管理该会话集合（而另一套基于会话路径的记忆入口则会拒绝向已归档会话发起管理写入）。已墓碑删除的所有者名下集合不可访问；工作区层面的生命周期限制对两套入口同时生效。

## 集合内文档规格 {#collection-documents}

URL 锁定目标集合后，文档 `path` 使用集合内相对路径（如 `notes.md` 或 `skills/review-checklist`）。它们只是数据库中的逻辑路径名，绝非 Runner 本地文件系统路径。路径最长 128 个字符，必须以小写字母或数字开头，后续仅允许包含小写字母、数字、`_`、`-`、`.` 或 `/`。<br>每个集合最多容纳 64 篇文档（含技能文档），单篇文档上限为 64 KiB UTF-8 文本。第二个集合拥有各自独立的 64 篇文档配额。

## 带版本条件的写入 {#conditional-writes}

每一次 HTTP 文档写入、编辑与删除都必须显式传入 `expected_public_id` 与 `expected_lock_version`：传入 `null`/`null` 仅允许在尚不存在的路径上新建文档；传入观测到的文档 UUID 与非负版本号则仅允许替换或删除那篇确切文档（编辑与删除必须传入非空对）。缺少条件或格式非法返回 `400 parameter_missing` 或 `parameter_invalid`。

版本条件在现有的所有者/集合变更事务内原子校验。若目标文档已被修改、删除或重建，或者在已有文档的路径上尝试新建，均会返回 `409 stale_object` 且不改动任何内容。替换操作保留原文档 UUID 并递增其版本号；删后重建则会分配全新的文档 UUID。

本页集合文档 URL 本身已固定了目标集合；而通过[会话记忆绑定写入](conversation-memory.md#conditional-writes)时（包括在空路径新建）还必须额外传入 `expected_collection_public_id`，防止会话中途切换绑定把针对旧集合拟定的修改误写入新目标。遇到版本冲突时，切勿仅刷出最新版本号就将基于旧快照算出的旧内容原样自动重放。

面向模型的内核记忆工具保留常规的全量覆盖与精确片段替换语义，不接受上述 HTTP 版本条件参数，也不对基于陈旧模型上下文生成的覆盖提供并发保护。凡是由后台自动化流程基于某次历史快照推导出的记忆修订提案，均应通过本页 HTTP 接口携带原快照的版本条件提交。

## 技能路径与工具提供方覆盖 {#skills-and-provider-overrides}

在人类用户、Agent、发言人及工作区集合中，`skills/<name>` 专用于存放技能文档：技能名仅允许使用小写字母、数字与单个连字符，最长 64 个字符，且必须附带非空且不超过 1024 字节的 `description`。会话级集合不支持创建技能文档；普通记忆文档不能携带技能 `description`；面向模型的记忆写入工具也无权修改保留的 `skills/` 行。

当工作区为 `nexus.memory` 启用了外部工具提供方覆盖时，通过工作区集合及该工作区下各会话集合读写普通记忆文档均会以 `409 memory_overridden` 拦截，直接使用集合 UUID 亦无法绕过。但集合自身的元数据与生命周期管理仍作用于内核集合，且显式指名的 `skills/<name>` 技能路径仍由内核直接处理。用户、Agent 与发言人层级的集合资源完全独立于工作区覆盖设置。

## 通用状态码 {#common-status-codes}

| 状态码 | 错误码 | 含义 |
| --- | --- | --- |
| `400` | `parameter_missing`, `parameter_invalid` | 缺少必填的版本条件或标量参数，或参数格式非法。 |
| `403` | `not_authorized` | 调用者可见该资源，但无权执行此项变更。 |
| `403` | `memory_read_only` | 目标集合已归档，或所选绑定为只读权限。 |
| `404` | `not_found`, `memory_not_found` | 集合对当前调用者不可见/不存在，或目标文档不存在。 |
| `409` | `stale_object` | 观测到的集合版本号或文档条件已不再匹配当前状态。 |
| `409` | `memory_overridden` | 普通记忆内容已交由该工作区选定的外部工具提供方接管。 |
| `422` | `memory_full`, `memory_document_too_large`, `memory_content_invalid`, `memory_path_invalid` | 超出集合文档篇数配额、单篇大小上限，或内容/逻辑路径名校验失败。 |
| `422` | `skill_scope_unavailable`, `skill_name_invalid`, `skill_description_required`, `memory_description_invalid` | 技能所属作用域、技能名称或描述校验失败。 |
| `422` | `memory_edit_invalid`, `memory_edit_not_found`, `memory_edit_ambiguous` | 待替换旧文本为空、未找到，或出现了不止一次。 |
| `422` | `memory_pattern_invalid`, `memory_pattern_too_costly` | 正则表达式语法非法，或超出了执行复杂度预算。 |
| `422` | `memory_scope_unavailable` | 请求的发言人或默认集合操作不可用（包括默认集合已被删除）。 |
| `422` | `validation_failed` | 集合名称或描述字段校验失败。 |

常规的成员鉴权错误与速率限制响应同样适用。
