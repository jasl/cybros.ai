---
title: "会话（Conversations）"
description: "会话核心资源——创建会话、回答者与访问权限载体、列表与投影结构、归档与删除、子智能体、分支与侧边会话、累计用量以及单会话成本上限。"
---

# 会话（Conversations）

`Conversation` 是时间线聚合根：由按位置排序的轮次（Turn）序列（每轮挂载各自的候选回答 Variant 与定稿正文）、充当消息信封的持久化输入队列（Input queue）、零拷贝引用的分支（fork）血统，以及逐会话独立的事件重放流共同构成。

默认情况下，内核基于其掌握的历史、记忆与提示词文档自动编译组装每轮回复提示词；`context_mode: "raw"` 则是供调用者逐字完全接管整份提示词的高级逃生舱口。

已完成的会话执行遵循[执行明细保留期](execution-retention.md)规则：在底层执行细节到期回收后，对话正文依然永久可读。

## 相关子资源文档 {#the-rest-of-this-resource}

| 文档页面 | 负责契约范围 |
| --- | --- |
| [会话输入](conversation-inputs.md) | 等候队列：提交消息、读取队列及其编辑/删除/重排接口 |
| [会话输入字段](conversation-input-fields.md) | 输入携带的每一个字段详解（含附件处理） |
| [内核回执投递（Kernel mail）](conversation-kernel-mail.md) | 由内核自行写入的后台结果与子会话回执输入 |
| [会话轮次](conversation-turns.md) | 时间线、候选集、编辑、重新生成、激活、撤销、停止执行与视图状态 |
| [会话上下文](conversation-context.md) | 上下文估算与预览、按需压缩、自动修复以及封存请求读取 |
| [会话记忆](conversation-memory.md) | 参与回复组装的记忆文档、作用域、命名绑定与数据库技能 |
| [会话事件与实时流](conversation-feeds.md) | 事件游标重放、Action Cable 频道、实时文本流与进度流 |
| [提示词组装](prompt-assembly.md) | 组装轮次的块编译顺序、槽位内置宏与自定义模板语法 |
| [会话历史搜索](conversation-history.md) | 跨可读会话的全文关键词检索与有界上下文读取 |
| [会话诊断导出](conversation-export.md) | 将保留的消息正文、执行记录、用量与事件流式导出为压缩包 |
| [会话已存推理历史](conversation-reasoning.md) | 已完成候选回答的可展示推理窗口分页读取 |

## 路由 {#routes}

```http
POST   /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/takeover
GET    /agent_api/v1/workspaces/{workspace_public_id}/conversations
GET    /agent_api/v1/workspaces/{workspace_public_id}/conversations/archived
GET    /agent_api/v1/workspaces/{workspace_public_id}/conversations/{public_id}
GET    /agent_api/v1/workspaces/{workspace_public_id}/conversations/{public_id}/children
POST   /agent_api/v1/workspaces/{workspace_public_id}/conversations
PATCH  /agent_api/v1/workspaces/{workspace_public_id}/conversations/{public_id}
DELETE /agent_api/v1/workspaces/{workspace_public_id}/conversations/{public_id}
POST   /agent_api/v1/workspaces/{workspace_public_id}/conversations/{public_id}/archive
POST   /agent_api/v1/workspaces/{workspace_public_id}/conversations/{public_id}/unarchive
POST   /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/forks
PUT    /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/default_runner
PUT    /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/access
```

## 创建会话 {#create-a-conversation}

### 端点 {#endpoint}

```http
POST /agent_api/v1/workspaces/{workspace_id}/conversations
```

### 请求 {#request}

携带调用者的 `Idempotency-Key` 请求头：

```json
{
  "conversation": {
    "title": "Kitchen",
    "metadata": {},
    "cost_limit": null,
    "billing_subject": null,
    "default_runner_executor_public_id": null,
    "answering_user_public_id": "@lark",
    "access": { "default": "full", "entries": [{ "handle": "@ada", "level": "read" }] }
  }
}
```

### 响应 {#response}

返回 `201`；使用完全相同的幂等键与请求体重放时同样返回 `201` 及原始响应体。首次创建时响应头 `Idempotency-Replayed` 为 `false`，重放时为 `true`。

### 回答者（Answerer） {#the-answerer}

`answering_user_public_id` 指定负责回答该会话的默认 Agent：其配置声明决定每个未另行寻址回复队首采用哪种执行引擎，其 `system_prompt` 槽位引导每一轮组装提示词，且默认 Runner 的可用资格也对照该 Agent 的身份进行判定。

省略时，由创建者自己担任该会话的默认回答者：Agent 创建会话时自带其执行引擎；人类成员创建会话时则为纯聊天会话，直至在具体输入上点名某个 Agent 档案。除非指定的目标是同一账户下且在该工作区拥有写权限的活跃 Agent，否则一律拒绝并返回 `422 answerer_not_eligible`——目标不存在、指向人类成员、系统内置用户、已移除或受专属工作区写围栏限制（dedication-fenced）的档案均统一归为无资格而不泄露内部细节。该字段在创建后永久冻结不可修改，创建分支（fork）时原样复制。

### 创建时的默认 Runner {#the-default-runner-at-birth}

`default_runner_executor_public_id` 可选地指定一个当前可用且该会话回答者有权使用的 Runner；省略时默认 Runner 为 `null`。未显式指定目标的客户端编排 Runner 步骤在受理时解析并固定该默认 Runner，而面向模型的工具声明则直接携带具体的 Runner 路由。创建请求的幂等信封包含该偏好字段。

完整详情投影（Full）包含 `default_runner: {executor_public_id, display_name, presence, last_seen_at?} | null`（其中 `presence` 仅供界面展示参考）；列表摘要投影（Basic）省略 `default_runner`，而 `answering_user_public_id` 在两种投影中均包含。

### 创建时的成本上限 {#the-cost-limit-at-birth}

`cost_limit` 是以账户所配置成本单位计价的可选十进制数字字符串；省略或传 `null` 表示不设上限。该字段纳入创建请求的幂等信封计算。数值范围限制、准入拦截范围与超限恢复流程详见下文的[成本上限](#cost-limits)。

### 创建时的记忆绑定 {#memory-at-birth}

可选字段 `memory_context` 用于选择具名记忆集合绑定；传 `null` 采用默认根集合。完整会话文档将保存的原始选择作为 `memory_context` 返回，并将结合回答者档案限制解析后的实际绑定作为 `effective_memory_context` 返回。未固定主体的 `speaker/` 根路径会在实际执行启动时绑定当次输入的真实 `Speaker`；只读管理接口不会根据过往轮次臆测发言人主体。绑定语法与权限规则详见[会话记忆](conversation-memory.md)。

### 创建时的访问权限载体 {#the-access-carrier-at-birth}

完整会话文档携带 `access: {default, entries: [{user_public_id, handle, kind, display_name, level}]}`：其中 `default` 定义所有未在 `entries` 中点名主体的默认访问级别（`full | read | none`），`entries` 则为每位被点名主体各设一条显式级别。会话的创建者与默认回答者**按血统推导固定拥有 `full` 权限**，绝不会作为条目出现在 `entries` 中；`none` 表示彻底隐藏。未显式指定时，新会话对工作区全体可访问成员默认均为 `full`，且访问权限载体支持创建后随时整体替换。

创建请求体中的 `access` 指定默认级别与条目列表——每条格式为 `{user_public_id, level}` 或 `{handle, level}`（成员句柄支持写 `@lark` 或 `lark`，在入口处统一解析，单条内二选一不可混写）。可用的成员 ID 与句柄可通过 `GET …/workspaces/{id}/principals` 获取。省略 `access` 等价于 `default: "full"` 且 `entries` 为空。

凡指定了不允许写入条目的主体，一律统一返回 `422 principal_not_eligible`（单一错误码不附带细分原因，因为所有合法成员列表调用者自己本来就能查到）：包括创建者本人、指定的默认回答者（两者均天然拥有推导 `full` 权限，写进条目反而失真）、系统内置用户、未知的 ID 或句柄、通过任一写法重复点名同一主体，或同一条目同时写了 `user_public_id` 与 `handle`。未知的级别名称或默认级别则返回 `422 validation_failed`。

`access` 按请求传入的原始数组顺序纳入创建幂等信封计算：在此接口上数组顺序本身构成请求身份的一部分，因此重放时若调整了相同条目的排列顺序或省略了它们，会返回 `409 idempotency_envelope_mismatch`；被拒绝的创建请求不会落库保存幂等回执，原幂等键可自由修正后重试。列表摘要投影不包含 `access`，完整详情投影中该字段永不为 `null`。返回条目自带主体的 `display_name`，客户端无需二次查表即可直接渲染权限列表。

### 权限级别决定入口可见性 {#the-level-is-the-door}

`none` 代表隐藏抹除（conceal）。成员平面上围绕该会话的**每一个入口**——会话列表、详情查询、轮次、事件重放与实时频道、输入队列、键值存储、会话记忆、创建分支、创建或分支幂等回执重放，以及其名下任一轮次所托管 Run 的所有子路由——对 `none` 权限主体一律返回 `404`（与已标记墓碑的数据行完全一致），绝不会返回承认该会话存在的 `403`。

`read` 代表只读：所有读取接口正常返回，而所有写入与控制接口一律返回 `403 not_authorized`——涵盖提交输入、重命名/改元数据、归档、取消归档、删除、创建分支、轮次编辑/重新生成/取消/删除/改视图状态、请求压缩、写键值存储、写记忆管理接口、修改默认 Runner 偏好，以及托管 Run 上的全部控制命令。

`full` 即完整的读写与控制权限（仍须与所在 Workspace 的写权限同时满足）。

内核自身的内部动作绝不受成员访问级别阻拦：回答者引擎照常写入其回复轮次，后台任务的回执也无论发起 Run 的创建者当前持有什么级别，都会照常作为内核回执邮件投递落地。

## 替换访问权限载体 {#replace-the-access-carrier}

### 端点 {#endpoint-1}

```http
PUT /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/access
```

### 请求 {#request-1}

传入 `{ access: { default, entries?: [{ user_public_id | handle, level }] } }`——全量替换默认级别与显式点名条目（省略 `entries` 等价于传空数组 `[]`）。采用标准全量替换语义：仅支持 `PUT`（不设 `PATCH` 变体），天然按值幂等，无需幂等键回执。

### 谁可以修改权限 {#who-may-change-it}

拥有完整控制权即包含修改权限的权力：调用者必须在该会话上拥有 `full` 权限（创建者、默认回答者或被列为 `full` 的显式条目），且同时在所在工作区具备写权限。被列为 `read` 的主体调用此接口会收到 `403 not_authorized`（严禁自我提权）；被设为 `none` 隐藏的主体则在进入权限判定前就会直接收到 `404`。

创建者与默认回答者按血统推导永远拥有 `full` 权限，因此绝不可能被锁在门外。拥有 `full` 权限的协作者可以收窄 `default` 默认级别。

### 响应 {#response-1}

返回 `200` 及更新后的完整会话文档；若提交的权限集合与当前完全一致，则直接返回 `200` 且不产生任何数据库写入。`422 principal_not_eligible` 与 `422 validation_failed` 校验规则与创建时一致；已标记墓碑的会话返回 `404`；回收站中已归档的会话依然允许修改访问权限（因为“谁有权查看回收站中的这条会话”属于访问治理而非对话内容修改）。

每次发生实质性权限变更时，内核会在会话事件流上播报一条 `access_changed` 事件——`{default, entries: [{user_public_id, level}], by, kind}`，记录操作者类型（`human | agent`）——且绝不会递增 `context_revision`（因为提示词组装从不读取访问权限载体）。

Agent 可通过 `GET /agent_api/v1/profile`（`member.public_id`）获知自身 ID，并通过 `GET …/workspaces/{id}/principals` 查得同工作区其他成员及其人类负责人的身份信息。

## 设置默认 Runner {#set-the-default-runner}

### 端点 {#endpoint-2}

```http
PUT /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/default_runner
```

### 请求 {#request-2}

传入 `{default_runner: {executor_public_id: UUID | null}}` 替换可空的默认 Runner。仅限该会话的默认回答者使用其成员凭据调用，或同时具备会话与工作区写权限的人类成员调用；其他 Agent 以及执行器传输平面凭据均无权修改。

### 响应 {#response-2}

返回 `200` 及完整会话文档；重复提交相同值天然幂等。指定的 Runner 不存在时返回 `404 runner_not_found`；不处于可用状态或该回答者无权使用时返回 `409 runner_not_eligible`。

发生变更时会播报 `default_runner_changed` 事件，且**仅对变更之后新受理的任务生效**。此前已受理任务的目标 Runner 身份、审批挂起、截止时钟、执行认领、后台子进程以及已冻结的工具声明均继续绑定在其原始目标上，绝不会中途迁移。

## 列出会话 {#list-conversations}

### 端点 {#endpoints}

```http
GET /agent_api/v1/conversations
GET /agent_api/v1/workspaces/{workspace_id}/conversations
GET /agent_api/v1/workspaces/{workspace_id}/conversations/archived
GET /agent_api/v1/workspaces/{workspace_id}/conversations/{public_id}/children
```

### 各列表包含的会话范围 {#which-rows-each-list-holds}

工作区默认列表（`GET …/workspaces/{workspace_id}/conversations`）是日常工作台视图：仅返回未归档、顶层且非侧边会话（Side）的记录。传入 `?side=1` 则专门列出该工作区下（任意父会话名下）的所有侧边会话——侧边会话在界面上通常默认收起，这是枚举它们的唯一入口；传入其他任何值均回到默认列表行为。

`/archived` 是回收站专属视图，列出已归档的顶层会话。

全局跨工作区列表 `GET /agent_api/v1/conversations` 列出调用者在所有可访问工作区（包含已归档工作区，排除已删除工作区）内可读的根会话，默认同时包含未归档与已归档会话；可通过 `archived=0|false` 或 `archived=1|true` 筛选单一状态。派生的子智能体会话与侧边会话不包含在内；普通分支会话（fork）属于独立根会话，正常包含在内。

跨工作区列表与工作区工作台/归档列表均支持按 `answering_user_public_id` 过滤。跨工作区列表还额外支持成对传入 `metadata_key` 与 `metadata_value`，对顶层字符串元数据键值做精确相等匹配：两个参数均须非空，键名上限为 `128` 字节，值上限为 `1024` 字节。上述过滤条件与调用者的读取权限均在分页前先行生效。应用层 `metadata` 对内核而言完全不透明，无任何内核内置语义。

列表摘要（Basic）与完整详情（Full）两种投影均固定包含 `workspace_public_id` 与 `lock_version`。读取或操作历史会话时请直接使用会话自身记录的 `workspace_public_id` 定位，调用者在客户端界面当前切换选中的工作区不会改变历史会话的实际归属位置。

尚未被人类接管的子智能体会话（`parent` 非空且 `taken_over_at` 为 `null`）属于生命周期从属节点：已知 ID 时可直接点查，列表则仅通过其父会话的嵌套资源 `/children` 经由统一的读取权限漏斗按键集游标分页列出；主工作列表不提供 `?parent=` 过滤参数。

### 排序与游标 {#ordering-and-cursors}

跨工作区列表、工作区默认列表、归档列表与 `/children` 子列表均支持 `order_by=public_id|last_activity_at` 与 `order=asc|desc`（默认值分别为 `public_id` 与 `asc`）。按活跃时间排序时以同方向的 `public_id` 作为并列决胜键（tie-breaker）。构建按最近活跃倒序排列的侧边栏时，请请求 `order_by=last_activity_at&order=desc`。

翻阅下一页时原样传入上一页返回的 `pagination.next_after`，并保持两个排序参数完全不变。混用不同排序键或不同排序方向的游标会返回 `400 parameter_invalid`，传入未知的排序枚举值同样如此。活跃时间游标内部保留微秒级时间戳精度。

分页实时读取最新活跃状态：若某个会话在两次翻页请求之间产生了新活动，其排序位置可能跨越分页边界前移；因此前端侧边栏在纳入新活动时应从第一页重新刷新。

### 两种投影中的血统字段 {#lineage-on-both-shapes}

Basic 与 Full 两种投影均包含 `source_conversation_public_id: UUID | null`：标识普通分支（fork）或侧边会话（Side，含从空会话开启的 Side）的**直接源会话**。该值直接推导自直接祖先边（与具体历史轮次最初由哪个祖先产生无关）；对于原生根会话、当前调用者无权读取源会话或源会话已标记墓碑的情形，该值为 `null`。已归档但仍可读的源会话照常返回其 UUID。

该字段与描述 `spawn` 派生父子关系的 `parent` 块，以及记录具体分叉点的 `forked_from_turn_public_id` / 候选标识互不干扰、各自独立。

## 更新会话 {#update-a-conversation}

### 端点 {#endpoint-3}

```http
PATCH /agent_api/v1/workspaces/{workspace_id}/conversations/{public_id}
```

### 请求 {#request-3}

```json
{
  "conversation": {
    "title": "Kitchen plans",
    "lock_version": 2
  }
}
```

必须传入此前读取该 Conversation 时拿到的 `lock_version`，并至少传入 `title`、`metadata` 或 `cost_limit` 中的一项。省略的字段保持原值不变。`title` 传 `null` 或空白字符串会清空标题；`metadata` 为 JSON 对象，会整体替换原有元数据对象；`cost_limit` 接受十进制数字字符串，显式传 `null` 移除成本上限。

### 响应 {#response-3}

返回 `200` 及更新后的完整 Conversation（含最新的 `lock_version`）。携带当前最新版本号提交未发生实质值变化的修改会直接返回 `200`，且不递增版本号。

### 状态码 {#status-codes}

过期的版本号返回 `409 stale_object` 且不修改任何字段；请重新拉取最新状态合并后再提交，服务端绝不会自动基于新状态重试旧写入。缺失或格式非法的版本号返回 `400`（合法版本号为 `0` 至 `2147483647` 之间的整数）。字段值不合法返回 `422`；`metadata` 超出持久化体积上限返回 `413 content_too_large`。

已归档（archived）的 Conversation **允许仅修改 `cost_limit`**，以便为归档前已受理、因成本超限挂起的任务调高限额完成修复；若请求中同时夹带了 `title` 或 `metadata` 则会返回 `409 conversation_archived`（修改标题或元数据请先取消归档）。工作区可操作性检查与会话写权限要求照常生效。

## 归档与取消归档 {#archive-and-unarchive}

```http
POST /agent_api/v1/workspaces/{workspace_id}/conversations/{public_id}/archive
POST /agent_api/v1/workspaces/{workspace_id}/conversations/{public_id}/unarchive
```

归档操作会立即将该 Conversation 及其名下未接管的子智能体会话树一并移入可恢复的回收站。此后提交新的独立输入会拒绝并返回 `409 conversation_archived`。但归档前已经受理的排队输入与在途执行会在原会话内照常继续推进：任务派发、执行器认领、工具审批、追问回答、结果回执邮件、续接轮次以及执行期记忆写入均可正常完结。归档期间仅当介入指令通过 `expected_steering_run_public_id` 精确锁定仍在运行的活跃 Run 时才会被接受（且绝不允许回退转为新排队轮次）；已挂起的介入指令仍可晋升为 `steer_now`；已受理的 Run 仍可调用 `spawn`，新派生的子会话同样直接落入已归档子树中。归档绝不会隐式触发停止（Stop）——显式停止、工作区生命周期、删除会话以及侧边会话清理各自遵循独立的契约。

可见性变更会在归档事务内向子树中每一个被打标的会话各播报一条 `conversation_ended`（`reason: archived`）事件（见[会话事件与实时流](conversation-feeds.md)）。负责执行跟踪与结果投递的消费端应继续运行直至已受理工作定稿，切勿将该归档事件当作执行完结信号。系统允许从已归档的源会话创建分支（fork），因为创建分支本质上只是纯读取派生。

直接对子智能体会话调用归档会拒绝并返回 `409 subagent_follows_parent`（归档生命周期由根父会话统一印记）。侧边会话（Side）不支持归档（返回 `422 side_conversation`）；归档父会话时，内核会先行自动清理回收其名下所有存活的侧边会话（若有正在运行的侧边会话则由内核先行取消，绝不会因此拒绝父会话归档）。

取消归档（unarchive）会将整棵会话树一并恢复回工作台。直接对侧边会话或子智能体会话调用分别返回 `side_conversation` 与 `409 subagent_follows_parent`；归档父会话时已被清理回收的侧边会话不会随之复活。

## 删除会话 {#delete}

```http
DELETE /agent_api/v1/workspaces/{workspace_id}/conversations/{public_id}
```

表达删除意图的墓碑（tombstone）命令。直接对子智能体会话调用返回 `409 subagent_follows_parent`；当整棵会话树中任意节点仍有活跃工作正在运行时返回 `409 conversation_busy`。

删除事务会在子树内每一个被打标的会话上播报一条 `conversation_ended`（`reason: tombstoned`）事件，作为该会话事件流永远承载的最后一条记录：Action Cable 立即推出该事件，下一次 HTTP 请求即返回 `404`（重复调用 `DELETE` 同样返回 `404`，墓碑态对外表现与不存在完全一致）。物理空间回收在固定的 30 天冷冻期满后执行；若仍有任何未删除分支子会话（fork）的继承闭包引用着该行，物理回收会继续自动顺延，直至所有引用解除。

对侧边会话（Side）调用 `DELETE` 会一步完成标记墓碑与立即回收：若其名下有正在运行的轮次会先行自动取消，并在当次调用中立即打标回收（当次返回 `204`，紧接着即为 `404`；空闲时立即物理清理，仅当被取消模型尝试的底层结算尚未落定期间受后台回收扫描周期界定）。侧边会话没有子节点，天然满足叶子优先清理顺序；父会话打墓碑时会先行清理其所有侧边会话，侧边会话绝不会反过来锁住父会话的回收。

物理回收会话时还会同步将其托管的所有底层 Run 标记为待删除：这些 Run 的执行历史遵循既有的结算与保留期规则销毁，绝不会脱离宿主变成工作区下孤立可见的独立 Run。

## 人类接管 {#human-takeover}

### 端点 {#endpoint-4}

```http
POST /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/takeover
```

### 鉴权要求 {#authentication}

此命令必须使用**人类成员（Human）的成员平面 Bearer 凭据**调用，且该人类成员须在目标 Conversation 上拥有当前有效的 `full` 完整权限以及所在 Workspace 的写权限。请在 Nexus 个人令牌设置中签发人类成员令牌并配置给 SDK 的成员客户端调用。账户 Owner 或管理员身份不能绕过会话 ACL 权限校验。Agent 成员凭据调用会收到 `403 not_authorized`；Platform API 凭据与执行器凭据无法通过此端点鉴权；仅凭浏览器登录 Cookie 也无法调用此接口。Nexus 与 `rho` 目前均不提供图形化接管按钮，统一通过 API / SDK 执行。

### 请求 {#request-4}

无需请求体字段，也无需 `Idempotency-Key`。目标必须是未归档的 `spawn` 派生子智能体会话；侧边会话（Side）与定时任务（Schedule）派生的子会话不支持接管。服务端严格从已鉴权的成员凭据推导操作者人类身份，绝不采信请求提交的任何 UUID 或 `origin` 字段。

### 响应 {#response-4}

返回 `200 {conversation: ...}`（采用标准 Full 完整投影）。Basic 与 Full 投影均包含可空的 `taken_over_at` 与 `taken_over_by_public_id` 字段。原有的 `parent` 块作为出生溯源记录永久保留；一旦接管时间戳非空，即表示该会话已晋升为独立的生命周期根会话——此后它会直接出现在常规会话列表中，同时从原父会话的 `/children` 列表及 `label` 标签查找中移除。对已接管会话重复调用此命令会在重新校验当前访问权限后，幂等保留最初的接管人、接管时间戳与唯一的那条生命周期事件。

接管过程原地平滑进行：原有的 Conversation、Turn、Variant、Run、正在进行的模型调用尝试以及工具认领全部无缝继续运行，无任何中断。从原父会话树发往该被剥离子树的待处理及已保留 `request` 请求，会自动解除原发起方的联动取消（Stop）所有权；而被剥离子树内部自发的请求仍保留原有的联动取消关系。若存在来自无关外部会话的待处理请求，接管会报错拒绝。接管完成后，对原父会话执行 Stop 或后台清理将无法再取消这棵已独立子树中的工作；而直接对被接管会话本身调用 Stop 依然完全有效。原回答者 Agent 保留其在该会话上的常规 `full` 权限（包括继续通过显式 UUID 向其发送消息）。

原父会话树中尚未完结的委托完成跟踪任务（completion Tasks）会立即以 `status: completed` 和结构化结果 `outcome: taken_over` 完结结算，并在结果中完整保留精确的 `conversation_public_id`、`input_public_id`、可空的 `turn_public_id`、`variant_public_id`、`run_public_id`，外加 `taken_over_at` 与 `taken_over_by_public_id`；此前已正常完结的历史结果保持不变。现有的等待与回执邮件机制会据此解除完成义务并投递未读完结通知；接管绝不会重跑已完成的工作，也不会另启替代 Run。

横跨原会话树与被剥离子树之间的双边通信链接（Conversation links）会自动关闭并标记 `close_reason: taken_over`；其尚未消费的链接消息，以及从原会话树排入被剥离子树等候队列的未消费直接消息均会被一并清除；而被剥离子树内部的链接以及此前已被物化消费的历史消息完整保留。事件流上会记录唯一一条 `conversation_taken_over` 事件。若遇到网络超时等不确定响应，请先读取会话最新状态确认是否已生效，再决定是否重试。

### 状态码 {#status-codes-1}

| 状态码 | 含义 |
| --- | --- |
| `200` | 成功完成接管，或此前已被接管 |
| `401` | 凭据缺失、无效、已过期或用错了权限平面 |
| `403 not_authorized` | 调用者为 Agent，或人类成员缺少 `full` 写权限 |
| `404 not_found` | 会话不存在、被设为 `none` 隐藏，或已标记墓碑 |
| `409 conversation_archived` | 受影响的会话分支处于已归档状态 |
| `409 not_subagent` | 目标会话不具备合法的 `spawn` 子智能体出生溯源 |
| `409 source_stopped` | 原父会话的源切断（Stop）或请求取消已抢先一步获胜 |
| `409 conflicting_request_owner` | 存在来自无关外部会话的活跃或排队请求 |
| `409 conversation_busy` | 锁竞争或有已发布观测器等待派发；未做任何状态修改 |

### SDK 调用 {#sdk-calls}

请使用配置了人类成员平面凭据的 SDK 客户端调用。各语言方法均返回完整的 Conversation 投影，遇到拒绝时直接抛出对应异常而不会自动盲目重试。

```ruby
human.workspace(workspace_id).conversation(conversation_id).takeover
```

```typescript
await human.workspace(workspaceId).conversation(conversationId).takeover();
```

```rust
human.workspace(workspace_id)?.conversation(conversation_id)?.takeover().await?;
```

## 子智能体会话 {#subagent-conversations}

子智能体会话仅由内核的 `spawn` 编排工具创建（见 [Runs](runs.md)），挂载在发起 `spawn` 的 Run 所属会话名下，它不是历史分支（fork）。在发生人类接管之前，它不能直接作为归档或删除接口的目标：父会话的归档/删除操作会统一作用于当前整棵生命周期树，且父会话的 `POST …/cancellation` 会递归停止衍生自父会话执行所有者的全部工作（包含尚未解除绑定的子智能体请求）。

当发起方捕获了[委托角色目录（delegation catalog）](profile-configuration.md#delegation-catalog)时，`spawn.declaration` 会从中选取一个角色叶节点配置，子会话则保留发起方的回答主体身份。该子 Conversation 独立于首条输入或派生它的源 Run，持久化持有这份捕获的配置声明、模型选择意图与有序备选回退列表：其详情投影上报 `agent_configuration_present: true`（普通会话为 `false`），对其创建分支（fork）也会保留这些默认配置。此后向该子会话发起不带模型参数的发送或上下文估算时，会自动解析子会话自身的当前模型与默认配置；单次输入上显式传入的覆盖参数则仅作用于当次输入，不会改写保存的角色或子会话默认配置。

父节点溯源事实在 Basic 与 Full 两种投影中统一表示为 `parent: {public_id, spawn_node_key, label} | null`：

**`public_id`** 为父会话的公开 UUID 快照，即使父会话日后被物理回收依然持久保留。

**`spawn_node_key`** 是创建该子会话的那次 `spawn` 工具调用的任务 key（即发起模型的返回句柄）；`spawn_node_id` 具有唯一约束（每次 `spawn` 调用最多对应一个子会话），一旦源派生 Run 被物理回收，其随源 Run 置空后变为 `null`。

**`label`** 是 `spawn` 调用赋予它的可选短标签（未指定时为 `null`），格式须匹配 `[a-z0-9][a-z0-9_-]*`，最长 `64` 个字符，在同一个父会话当前未接管的从属子会话集合内唯一。一旦发生人类接管，该标签在原父会话名下即被释放可供新子会话复用，而独立出去的会话仍在其 `parent` 出生溯源块中保留原标签值。

若未使用捕获的委托角色目录，子会话由派生者档案创建，并通过与 `POST …/conversations` 相同的回答者校验规则交由选定的档案作答（既可以是创建者自身作为同身份子智能体，也可以是点名的对端协作者 Agent）。子会话复制父会话的访问权限载体（将父会话的显式条目外加父会话推导出的 `full` 二元组具象化为条目，再剔除子会话自身天然推导拥有 `full` 的创建者与回答者）以及计费归属对。

`spawn` 默认继承发起方冻结的默认 Runner（除非显式通过 `default_runner_executor_public_id` 指定另一个 Runner 或 `null`）。Nexus 基于子会话自身回答者的工具源配置与所选 Runner 重新组装子会话的工具集，而绝不是简单照抄父会话的工具表（见[工具组装与路由](tool-assembly.md)）；若所选 Runner 对子会话回答者无资格则会直接拒绝创建。子会话继承源执行的记忆绑定与 `Speaker` 主体，并受子会话自身回答者档案的记忆限制进一步收窄：此时 `speaker/` 归属“子会话回答者 + 同一位原始 `Speaker`”，绝不会错误指向回答者的人类负责人。继承的 `subtree` 会话可达范围（conversation reach）自动收窄为该子会话及其自身后代子树。侧边会话（Side）绝不允许发起 `spawn`，也绝不能充当子会话的回答者。

`spawn` 的 `lifetime` 参数控制的是**初始委托请求的完成汇报义务**，而非子会话本身的存续寿命：`turn` 要求在发起方本轮最终回复交付前拿到原始执行的报告，而 `conversation` 允许在主回复结束后通过内核回执邮件异步送达。无论哪种模式，子会话在此后均保持可复用状态——后续追加的 `send`、人类直接输入以及手动重新生成均属于各自独立的新工作。

## 分支会话（Forks） {#forks}

### 端点 {#endpoint-5}

```http
POST /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/forks
```

### 请求 {#request-5}

传入 `fork: { turn_public_id, variant_public_id?, title? }`。

### 响应 {#response-5}

返回 `201` 及 `{conversation, runner_effects}`；精确幂等回执重放同样返回 `201` 与原始响应体，响应头 `Idempotency-Replayed` 区分首次创建（`false`）与重放（`true`）。

子会话采用按引用闭包共享前缀机制：分界点轮次（boundary turn）被采纳为子会话自身可编辑的最新轮次——其正文直接按条目引用指向相同的底层不可变分片，零正文拷贝开销——同时将源会话在分叉那一刻的视图状态快照冻结下来。

子会话沿用源会话的回答者：`answering_user_public_id` 原样复制、绝不重新推导，发起分支操作的调用者不会因此变成回答者。

访问权限载体随分支一并派生：除发起分支的调用者本人自动成为新子会话的创建者（天然推导拥有 `full`）外，其余每位主体在子会话上的权限级别均与分叉时刻源会话上的有效级别完全一致——系统复制分叉瞬间的 `access.default` 与显式条目，将源会话按血统推导拥有 `full` 的主体（源创建者、源回答者）具象化为显式 `full` 条目（若其恰好也是子会话自身的创建者或回答者则省略），并移除发起分支者本人多余的显式条目。

指向被隐藏抹除（`concealed`）的轮次或候选返回 `404`；指向尚未定稿的候选返回 `variant_not_forkable`；分支继承链深度超限返回 `fork_too_large`。

### Runner 副作用（Runner effects） {#runner-effects}

副作用投影结构为 `{status, runners: […]}`。系统扫描源会话可达历史中**严格位于分叉点之后**的所有候选回答与所有轮次（含后来被 `concealed` 的轮次），按实际认领（claim）先后顺序为每个曾被触碰过的 Runner 提取最早一次写操作记录 `{runner_executor_public_id, run_public_id, task_key, checkpoint?}`（每个 Runner 独立判定最早一次认领写入，后续重试不会覆盖首次写入记录）。若没有任何 Runner 发生过认领写入，则 `status` 为 `untouched` 且数组为空；若后方存在已清理执行明细的过期 Run 导致无法排除写入可能，则返回 `unavailable` 及原因。幂等回执重放返回完全相同的副作用投影。

连带环境回滚的分支（Rewind）正是通过组合本分支接口与现有任务接口实现的：SDK 针对每个记录在案的 Runner，携带其 `checkpoint` 与存储标识（`store`）分别发起 `checkpoint_restore` 任务请求；必要时还可通过 `checkpoints` 工具按源 `run_public_id` 检索检查点记录。回滚结果按每个 Runner 独立汇报（涵盖检查点不可用、拒绝回滚与部分恢复等情形）。切换会话的默认 Runner 不会转移其他 Runner 上的本地文件或检查点所有权。

## 侧边会话（Side conversations） {#side-conversations}

传入 `fork: { side: true, title? }` 开启侧边会话，无需指定轮次。它自动继承源会话当前已定稿的历史前缀，并且当源会话末尾轮次正在运行（或虽未交付但底层挂起 Run 仍可恢复）时，会为该当前轮次已持久化落库的部分拍摄一份静态快照（若主回复已交付而仅剩后台任务在跑，则该轮本身已属定稿历史）。与 `side: true` 同传的 `turn_public_id` 和 `variant_public_id` 不会被读取生效，但仍会纳入幂等信封摘要计算。

### 参考轮次 {#the-reference-turn}

已定稿的历史前缀通过常规闭包按引用共享；而正在运行的当前轮次则会在原位置转化为一个归属侧边子会话所有的**参考轮次（reference turn）**，标记 `reference: true`，挂载一个状态为 `completed` 的静态快照候选且不含 `run_public_id`。此处的 `completed` 仅表示参考快照本身已封存固定，绝不代表父会话的原任务已经跑完。

该快照涵盖原轮次的提问与前导序言、已落库的模型轮次、已完成的工具结果、未完工作状态说明以及已绑定附件（推理内容仍按目标模型的常规推理重放策略处理）。父会话后续的完结、重试、上下文压缩、剪枝或保留期清理均无法改变这份已捕获的静态材料；尚未落入持久化模型轮次的流式内存中 token 不包含在快照内。因此，即便在父会话刚刚跑第一轮的中途开启侧边会话，也能顺利继承当前已产出的阶段性成果。

参考轮次不拥有任何 Run 或任务，不支持编辑、重新生成、切换激活候选或单独硬删除；父会话在原轨道上完全独立地继续运行。`forked_from_turn_public_id` 记录被捕获的当前运行轮次（若无未定稿轮次则记录最新的已定稿轮次，此前因撤销删除留下的空槽位保持空缺）。侧边会话沿用该运行中/可恢复末尾轮次的回答者，若无则沿用最新已定稿轮次的回答者，空历史会话则回退使用会话默认回答者。

### 参考分界消息 {#the-boundary}

侧边子会话在列表与详情两种投影上均标记 `side: true`。提示词组装会在继承历史及参考快照之后、侧边会话自身的首条输入之前，自动插入一条固定分界消息：角色为 `user`，内容为 `[The turns above are inherited from the parent conversation as reference. Only the turns after this point belong to this conversation.]`（紧跟在最后一条纳入窗口的继承轮次或参考轮次之后发出）。

因此，即便父会话尚无已定稿前缀、仅捕获了第一轮快照，也会正常插入该分界消息；而若当前裁剪窗口既不含继承轮次也不含参考轮次，则不渲染分界消息。在底层协议合并阶段，该 `user` 角色分界消息会按常规规则与侧边会话紧随其后的首条用户文本合并。

之所以使用 `user` 角色而非 `system` 角色，是因为 Anthropic 等协议会将所有 `system` 角色条目强行抽提到请求最顶部的系统提示词块中，一旦抽提就会改动请求开头的字节，直接破坏前缀缓存命中。

### 共享前缀与缓存收益 {#what-the-shared-prefix-buys}

已定稿历史严格保持源会话的内容与顺序，捕获的当前轮次快照紧随其后排在分界消息之前。要输出字节级完全一致的前缀以命中供应商缓存，还需要保持相同的推理重放与历史预算设置；快照本身在侧边会话后续多轮对话中保持恒定，推理重放与历史预算仍遵循目标模型的常规规则。

共享消息字节由内核保障，但供应商前缀缓存能否真正命中还取决于工具声明块是否一致：OpenAI 系协议将工具声明渲染在消息列表**之前**，因此如果侧边会话轮次通过 `tool_names` 收窄了工具集，就会导致开头字节变化从而无法复用父会话的缓存前缀。实际缓存读取命中情况还受供应商侧缓存存活时间影响，应通过返回用量中的缓存指标独立观测验证。

产品层期望附加的行为引导语（例如“你当前处于侧边旁路会话中，请简明扼要作答”）由调用者自行通过内联 `tail` 条目传入，内核绝不硬编码此类产品提示词；工具权限收窄同样由调用者像普通轮次一样按需传入 `tool_names` 控制。

### 侧边会话继承与拒绝的操作 {#what-a-side-copies-and-refuses}

侧边会话复制的会话级属性与普通分支一致：回答者、默认 Runner 偏好、计费归属对、记忆指针与键值存储条目；父会话事件流同样会播报一条 `fork_created` 事件，且父会话自身的对话记录绝不会被侧边会话污染改写。

侧边会话严禁再次创建分支——无论是普通分支还是二次侧边分支均返回 `422 side_of_side`。侧边会话不能调用 `spawn` 派生子会话，且编排工具 `send`、`status` 与 `cancel` 若将侧边会话作为目标会拒绝并返回 `side_conversation`。其生命周期规则如前文所述：不支持归档、`DELETE` 立即回收、父会话归档或删除时自动连带清理。至于“每个父会话最多同时打开一个侧边会话”或“空闲自动过期清理（TTL）”则属于上层应用策略（如 `rho` 的管理逻辑），并非内核硬性限制。

## 累计用量 {#cumulative-usage}

完整会话文档（Full）始终包含 `usage_summary`（列表摘要省略该字段）。它累计汇总归属本会话的所有已记录模型调用尝试，无论对应轮次或候选回答当前是否仍在时间线上展示：

```json
{
  "usage_summary": {
    "request_count": 2,
    "input_tokens": 1200,
    "cache_read_tokens": 900,
    "uncached_input_tokens": 300,
    "cache_creation_tokens": 100,
    "cache_hit_rate": 0.75,
    "output_tokens": 200,
    "reasoning_tokens": 40,
    "total_tokens": 1400,
    "cost_amount": "0.0042",
    "cost_complete": true,
    "cost_unit": "USD"
  }
}
```

`request_count` 统计不可变的模型调用尝试回执总数（包含瞬态重试与自动回退）。无工具直接回复、每一次重新生成候选、上下文压缩摘要模型调用，以及会话托管 Run 中的每一个模型步骤均计入其中。主回复结束后继续运行的后台工作仍归属原发起会话；补充回复轮次自身产生的模型调用则计入接收该回执的会话。停止执行、切换激活候选、撤销删除轮次或到期清理执行明细，**绝不会扣减**已经入账的历史累计用量。

派生的子智能体会话、普通分支（fork）与侧边会话（Side）各自只统计自己名下发生的执行：共享早期历史前缀或继承相同的 `billing_subject` 不会把源会话的历史账单复制过来；父会话的累计总额不包含子会话内部消耗的模型调用，但包含父会话在收到子会话回执后自己发起的模型调用。独立 Run 与 InferenceRequest 即便共用了同一个计费标识，也不会混入会话的 `usage_summary`。

各 token 计数器直接累加供应商实际回报的数值（供应商未上报的单项按 `0` 计入累加）。计算 `uncached_input_tokens` 时取 `input_tokens` 减去截断不超过 `input_tokens` 的缓存读取量；`cache_hit_rate` 用同一截断后的缓存读取量除以 `input_tokens` 并四舍五入保留 6 位小数（当 `input_tokens` 为 `0` 时省略该字段）。`reasoning_tokens` 与各缓存计数器描述的是已上报用量的细分构成，切勿将它们再次重复累加到 `total_tokens` 上。

`cost_amount` 是精确的十进制字符串，表示已知货币金额小计，绝不使用浮点数。`cost_unit` 为账户配置的不透明货币/成本单位字符串（未配置时为 `null`）。`cost_complete` 标明所有已计入的可计费尝试或中途放弃尝试是否均已算出确切金额（不计费的失败尝试无需金额也视为完整）：只要存在任何一次成功调用因未配置单价而缺少金额，`cost_complete` 即为 `false`；而显式配置为 `0` 单价的调用属于已知零金额，保持为 `true`。当 `cost_complete` 为 `false` 时，界面应将该金额展示为“已知部分小计”而非完整总额。事后修改模型定价绝不会重算历史回执。在尚未产生任何回执前，所有计数与金额均为零，且 `cost_complete` 为 `true`。

此处反映的是截至当前已入账的历史消耗，不包含仍在运行中工作的预估开销。可选的[单会话成本上限](#cost-limits)在准入检查时直接比对这里的已知金额小计。旁边的 `context` 块则继续独立上报最新一次成功请求的上下文窗口占用率，两者切勿混淆。`usage_summary` 严格遵循会话常规的成员读取权限（含只读访问与 `none` 隐藏），绝不会为系统管理员开辟查看具体会话明细的后门。

## 成本上限 {#cost-limits}

完整 Conversation 文档包含 `cost_limit`（十进制字符串或 `null`）与布尔值 `cost_limit_reached`（列表摘要省略这两个字段）。当设置了非空上限且 `usage_summary.cost_amount` 大于或等于该上限时，`cost_limit_reached` 为 `true`。在产生任何用量回执前，已知成本为零。

可在创建会话时或通过[更新会话](#update-a-conversation)接口设置上限。金额必须是有穷、非负、小于 `1e20` 且可用不超过 18 位小数精确表示的十进制数。设置非空上限要求账户已配置成本单位（`cost_unit`）；金额格式越界或账户未配置成本单位均返回 `422 validation_failed`。设为 `"0"` 会立即拦截后续所有有价模型调用尝试；设为 `null` 移除上限。凡拥有该 Conversation `full` 权限及所在 Workspace 写权限的成员（包括 Agent 本身）均可修改上限；仅具 `read` 只读权限的主体无权调整。

Nexus 在准入每一次有价模型调用尝试前，除了检查付款方成员预算外，还会同步检查本会话的已知金额小计：涵盖无工具直接回复、重新生成、瞬态重试、自动回退候选、内核自动压缩以及会话托管 Run 中的所有模型任务。一旦触及上限，准入层直接返回 `conversation_cost_limit_reached` 拒绝，绝不发起供应商网络请求，不产生新的用量回执，也不会触发自动模型回退。已知免费（零单价）与不计量的调用仍按常规准入规则放行。未知单价的消耗保持未知（即便当前已知金额低于上限，`cost_complete` 也可能为 `false`）。

这是一项**软上限（soft limit）**：此前已经获批放行的在途调用允许正常跑完并如实入账，并发请求与尚未落库的回执可能使最终累计金额略微超出设定值（无固定超支硬边界）。成本上限不冻结预扣余额，也不管辖外部委托工具在第三方平台产生的外部花销。上限仅约束当前 Conversation 自身的模型消耗；分支（fork）、侧边会话（Side）与 `spawn` 子智能体会话出生时默认不带上限并各自独立统计金额，共用 `billing_subject` 也不会将其他会话、独立 Run 或 InferenceRequest 的消耗合并计入。

对于由 Run 驱动的执行，因触及会话成本上限而被拒绝的模型任务无论其声明的 `on_failure` 策略是 `absorb` 还是 `propagate`，都会强制保留声明不变并进入可修复挂起状态；现有的显式失败裁决与并发定稿竞态规则照常适用。待其他已放行的并发任务定稿后，若该拒绝仍未解除，整个 Run 会停在 `needs_attention`。此时只需调高或清除会话成本上限，再显式[重试该失败任务](runs.md#retry-a-failed-task)即可：原有的 Run、Turn、Variant、任务 key 以及已完成的工具结果全部保留，已跑完的工具绝不会重跑，下游等待依赖的任务也能无缝继续。注意：仅修改 `cost_limit` 数值本身不会自动唤醒重启挂起任务；`Resume` 仅适用于主动暂停（paused）的 Run，而已被显式停止（stopped）的执行保持已取消终态。

对于无工具直接回复，对应 Variant 会停留在 `failed` 状态，且 `turn_status` 事件的 `failure_reason_key` 会上报该超限原因；调高或清除上限后，调用[重新生成](conversation-turns.md)为同一轮次创建新候选回答即可恢复。

## 外部渠道发言人 {#external-ingress-speakers}

创建会话输入时还支持传入 `speaker_public_id`，指向由当前已鉴权 Agent 控制的某个[外部渠道发言人（ingress Speaker）](ingress.md)。这是一个仅限创建时指定、专用于 `user` 角色消息的选择器，并纳入输入幂等回执摘要计算。

指定后，对应输入行与用户消息轮次上的 `speaker` 字段呈 `{speaker_public_id, kind: "ingress", display_name}` 结构（内部成员发言人保持原有结构不变，助手回复轮次依然标识作答的 Agent）。在组装提示词种子、历史记录、介入指令与压缩摘要材料时，外部渠道发言始终统一使用相同的 `SpeakerEnvelope` 信封包裹归属身份。配合 `kind: "message"` 可只被动记录外部群聊发言而不触发任何 Run 或模型调用。

## 移除 Agent 的影响 {#agent-removal}

在平台侧移除（remove）某个 Agent 会同步吊销其成员访问权限及 Agent 凭据，随后在后台异步强制停止（force-stop）其关联工作。这是既有成员移除操作的标准生命周期后果，并非新增的会话端点或所谓的 Agent 暂停接口。独立注册的 Runner 不受影响，其在被停止 Run 中持有的在途任务会收到常规取消通知。

受影响被强制停止的关联工作包括：以该被移除 Agent 作为创建者、会话默认回答者、当前轮次发起人或当前轮次回答者的会话，这些会话派生的关联子孙会话，以及仍在使用该 Agent 运行的存活历史/后台 Run。仅仅在早期历史轮次中曾经发过言，绝不会连累停止当前正由另一位无关 Agent 作答的轮次；分支（fork）共享早期历史前缀也不会建立联动停止关系。停止过程复用标准的强制停止机制：不会删除已有对话记录或此前已受理落定的结果，且迟到的晚到结果无法覆盖已取消的终态任务。

移除命令同步返回时保证的是**权限与凭据立即切断**，而非所有关联会话与任务瞬间进入终态：状态收敛可能存在短暂异步延迟，部分外部任务也可能自然走到原定截止时间过期结算。事务提交后的即时唤醒会启动后台清理，有界周期扫描则负责兜底恢复丢失的唤醒（包括常规时钟已冻结的暂停态工作）。清理作业执行前会复核该 Agent 当前是否仍处于已移除状态：若管理员在此期间已将其恢复（restore），清理作业会自动跳过该 Agent，防止滞后的旧清理任务误杀恢复后新受理的工作。恢复操作无需等待清理跑完，也不会复活已被吊销的旧凭据或已被停止的旧工作；系统不维护跨“移除—恢复”周期的逐条旧投递撤回承诺。恢复后重新发起一次 DeviceFlow 连接即可在保留的原 Agent 地址上签发全新凭据。

## 状态码 {#status-codes-2}

| 状态码 | 错误码 | 说明 |
| --- | --- | --- |
| `200 OK` | — | 成功读取、更新会话，或成功替换访问权限载体 / 默认 Runner。 |
| `201 Created` | — | 成功创建会话或分支（首次创建或幂等重放）。 |
| `204 No Content` | — | 成功执行墓碑删除。 |
| `400 Bad Request` | `parameter_invalid` | 传入了属于其他排序键或排序方向的游标，或传入了未知的排序枚举值。 |
| `403 Forbidden` | `not_authorized` | 在 `read` 只读权限下尝试发起写操作（包括只读主体尝试修改访问权限载体）。 |
| `404 Not Found` | `not_found` | 工作区或会话对调用者不可见、被设为 `none` 隐藏，或已标记墓碑。 |
| `404 Not Found` | `runner_not_found` | 指定的默认 Runner 不存在。 |
| `409 Conflict` | `idempotency_envelope_mismatch` | 同一幂等键被用于内容不同的请求（包括 `access` 条目顺序不一致）。 |
| `409 Conflict` | `conversation_archived` | 尝试向回收站中的已归档会话执行不允许的写操作。 |
| `409 Conflict` | `conversation_busy` | 会话树中仍有活跃工作正在运行时尝试删除会话。 |
| `409 Conflict` | `subagent_follows_parent` | 尝试直接对未接管的子智能体会话执行归档、取消归档或删除（应操作其根父会话）。 |
| `409 Conflict` | `runner_not_eligible` | 指定的 Runner 未处于活跃状态，或当前会话回答者无权使用它。 |
| `422 Unprocessable Content` | `answerer_not_eligible` | 指定的回答者无资格在此会话作答。 |
| `422 Unprocessable Content` | `principal_not_eligible` | 访问权限条目点名了不允许写入的主体。 |
| `422 Unprocessable Content` | `side_conversation` | 尝试对侧边会话执行归档或取消归档。 |
| `422 Unprocessable Content` | `side_of_side` | 尝试从侧边会话再次创建分支。 |
| `422 Unprocessable Content` | `variant_not_forkable` | 分支目标候选回答尚未定稿结算。 |
| `422 Unprocessable Content` | `fork_too_large` | 分支继承链超出允许深度上限。 |
| `422 Unprocessable Content` | `validation_failed` | 传入了未知的权限级别、默认级别或其他格式不合法的字段。 |
