# Agent API 工作区（Workspaces）

状态：已正式上线的 Agent API 资源。

工作区（Workspaces）是承载所有执行资源与业务内容资源的强制顶层容器。该成员平面资源对外暴露工作区集合查询、所有者管理指令以及严格的串行生命周期状态机。系统不预置默认工作区：首次查询返回空列表是完全正常的初始状态；当没有现成匹配的共享空间时，Agent 程序会自动创建属于自己的专属私有工作区。

之所以在成员平面提供工作区管理命令，是为了让持有**人类所有者成员凭据**的客户端能够直接在同一平面管理工作区聚合根。具备浏览权限但非人类所有者的 Agent 若调用所有者专属管理命令，将如实收到 `403 not_workspace_owner`。

## 路由 {#routes}

```http
GET    /agent_api/v1/workspaces
GET    /agent_api/v1/workspaces?state=archived
GET    /agent_api/v1/workspaces/{workspace_id}
POST   /agent_api/v1/workspaces
PATCH  /agent_api/v1/workspaces/{workspace_id}
PUT    /agent_api/v1/workspaces/{workspace_id}/access_mode
GET    /agent_api/v1/workspaces/{workspace_id}/messaging
PUT    /agent_api/v1/workspaces/{workspace_id}/messaging
PUT    /agent_api/v1/workspaces/{workspace_id}/tool_provider_overrides
GET    /agent_api/v1/workspaces/{workspace_id}/principals
GET    /agent_api/v1/workspaces/{workspace_id}/prompt_documents
GET    /agent_api/v1/workspaces/{workspace_id}/prompt_documents/{slot}
PUT    /agent_api/v1/workspaces/{workspace_id}/prompt_documents/{slot}
DELETE /agent_api/v1/workspaces/{workspace_id}/prompt_documents/{slot}
POST   /agent_api/v1/workspaces/{workspace_id}/ownership_transfer
POST   /agent_api/v1/workspaces/{workspace_id}/archival
POST   /agent_api/v1/workspaces/{workspace_id}/restoration
DELETE /agent_api/v1/workspaces/{workspace_id}?lock_version=...
```

- 默认的 `state` 查询范围为 `live`（涵盖 `active | restoring`）；`state=archived` 查询归档回收站（涵盖 `archiving | archived`）；传入任何其他值返回 `400 parameter_invalid`。已软删除（tombstoned）的记录在所有接口上均不可见。
- 专属可见性过滤（dedication visibility）在常规“所有者 / 访问模式 / 监护人”数据权限判定之后生效：对于 Agent 调用方，省略 `dedicated_to_current_agent` 或传 `false` 仅返回非专属（`agent_identifier IS NULL`）的工作区，传 `true` 则仅返回与当前 Agent 自身标识符相匹配的专属工作区；对于人类成员调用方，省略或传 `false` 返回其所有可访问的工作区，而传 `true` 则返回空列表。存在多个匹配的专属工作区是完全合法的。
- 专属标记本身不额外授予任何访问权限。底层精确的标识符完全在服务端内部解析，绝不出现在网络传输中；按 ID 直接单条读取保持常规访问权限语义，而专属工作区行则对标识符不匹配的其他 Agent 构成最后一道写入围栏。
- `GET …/workspaces/{id}/principals` —— **工作区主体列表**：列出所有可被写进该工作区内会话访问控制载体（access carrier）的账户成员——即所属账户下对该工作区具备有效访问权的每一个成员 User（无论是人类成员通过“所有者或全账户开放”覆盖获得访问权，还是 Agent 通过其活跃人类监护人派生获得访问权），涵盖两种主体类型，按显示名称排序，返回格式为 `{ principals: [{ public_id, handle, kind, display_name, agent_identifier, steward_public_id }] }`。每行固定包含全部字段——人类成员的 `agent_identifier` 与 `steward_public_id` 恒为 `null` 而非省略。`handle` 为成员的账户级唯一名称（匹配 `[a-z0-9][a-z0-9_-]{1,31}`），可直接用于会话访问载体及 Agent 选择器（如 `spawn` / `send` 的 `agent` 参数，或会话轮次的 `answering_user_public_id`，带 `@` 前缀或不带均可；而编排工具的 `to` 参数则通过公开 ID 或子会话标签指定目标会话）。Agent 的 `handle` 由内核分配，其监护人可重命名。系统内部虚拟用户不是成员，绝不出现在列表中。由于单个账户内有权访问某工作区的成员集合天然较小，本接口不设分页（与执行器列表形态一致）。这是成员平面**唯一**的用户目录接口：Agent 在此获知同侪 Agent 的 ID，并从自身所在行获知其人类监护人 ID；需要提供 Agent 选择器的客户端同样读取此处。无权浏览的工作区一律返回 `404`。
- 工作区列表采用键集游标分页：按列表自身的排序键列排列，默认升序（ASC），传入 `order=desc` 则按对应键列降序排列（因此在按名称排序的列表上 `desc` 表示字母逆序，而非最新创建）。不透明游标 `after` **内部绑定了翻页方向**：先按一个方向取页、随后改换相反方向续翻会导致往回重复扫描已读记录，因此系统会直接拒绝该组合并返回 `parameter_invalid`。`limit` 默认为 25，取值范围 `1–100`；非整数、小于 1 或大于 100 均返回 `400 parameter_invalid`。
- 除创建（`POST`）外，所有状态变更命令均强制要求传入乐观锁版本号 `lock_version`：`PATCH` / `PUT` / `POST` 命令放在请求 JSON 正文中，`DELETE` 则作为必填 URL 查询参数传入。缺失返回 `400 parameter_missing`；格式错误、负数或超出 PostgreSQL 32 位整数范围返回 `400 parameter_invalid`。

## 创建与幂等性 {#create-and-idempotency}

`POST /agent_api/v1/workspaces` 强制要求携带客户端生成的 `Idempotency-Key` 请求头（`1–255` 字节；缺失或为空返回 `400 idempotency_key_required`）。请求参数经白名单过滤后计算摘要：在 24 小时保留窗口内，相同幂等键搭配相同摘要会原样重放存储的 `201` 响应，搭配不同摘要则返回 `409 idempotency_envelope_mismatch`。首次创建响应携带 `Idempotency-Replayed: false`，重放响应携带 `Idempotency-Replayed: true`。重放前会先按调用方当前的权限范围重新核验目标工作区——若已失去访问权或工作区已被软删除，直接返回 `404`，绝不会泄露缓存的旧响应。

请求体（`workspace`）：必填 `name`、可选 `access_mode`（仅限人类主体指定），以及可选 `metadata`（JSON 对象，规范化 JSON 上限 2 KiB）。Agent 发起创建时强制设为 `private` 并从当前认证 Agent 自动派生冻结专属标记；人类发起创建时专属标记固定存为 `null`。`dedicated` 与原始 `agent_identifier` 不在任何创建参数白名单内，传入时像其他未知字段一样被直接忽略。专属关系完全由创建者身份决定并在创建瞬间永久冻结，不存在任何显式输入字段、修改参数或变更命令。

## 更新 {#update}

人类所有者可重命名处于活跃状态的工作区（包括当初由其名下 Agent 创建的专属工作区）。请使用该人类所有者的成员平面 Bearer 令牌：先通过 `GET /agent_api/v1/workspaces/{workspace_id}` 读取当前的 `workspace.lock_version`，再携带新名称与该版本号发送请求。路径中的公开 UUID 精确锁定目标工作区，即使存在同名工作区也互不干扰。

```http
PATCH /agent_api/v1/workspaces/{workspace_id}
Authorization: Bearer <member_token>
Content-Type: application/json

{"workspace":{"name":"OpenCode — Laptop","lock_version":3}}
```

成功返回 `200` 及更新后的 `workspace`（含最新递增的 `lock_version`）。若收到 `409 stale_object`，请先重新读取工作区获取最新版本号后再重试。

`PATCH /agent_api/v1/workspaces/{workspace_id}` 要求必传 `lock_version`，且至少提供 `name` 或 `metadata` 之一。传入 `metadata` 时必须为非 `null` 的 JSON 对象，且同样受规范化 JSON 2 KiB 上限约束：非对象值返回 `422 validation_failed`，超出体积上限返回 `413 content_too_large`。

## 所有者管理 {#owner-management}

切换工作区访问模式（`access_mode`）使用如下精确信封：

```http
PUT /agent_api/v1/workspaces/{workspace_id}/access_mode
Content-Type: application/json

{"access_mode":{"access_mode":"account_wide","lock_version":0}}
```

转移工作区所有权须指定同一账户下的一位活跃人类成员：

```http
POST /agent_api/v1/workspaces/{workspace_id}/ownership_transfer
Content-Type: application/json

{"ownership_transfer":{"target_user_public_id":"019f0000-0000-7000-8000-000000000401","lock_version":0}}
```

归档与恢复工作区共用相同的 `command` 信封：

```http
POST /agent_api/v1/workspaces/{workspace_id}/archival
POST /agent_api/v1/workspaces/{workspace_id}/restoration
Content-Type: application/json

{"command":{"lock_version":0}}
```

生命周期切换命令被接受时，返回的状态可能是过渡态 `archiving` 或 `restoring`。请等待工作区收敛至稳态 `archived` 或 `active` 并重新拉取最新 `lock_version` 后，再发起下一条生命周期命令。

## 读取消息策略 {#read-messaging}

工作区消息策略规定了哪些 Agent 可以通过内核的 `send`、`request`、`spawn` 机制联络当前工作区内的各个接收方 Agent，或与其建立[会话通信链接](conversation-links.md)。每个接收方 Agent 可设为公开（`public`）或私有（`private`）。该协作策略与工作区及会话的数据读写权限彼此独立。

### 端点 {#endpoint}

`GET /agent_api/v1/workspaces/{workspace_id}/messaging`

### 请求 {#request}

无请求体。任何对该工作区拥有数据访问权的成员均可读取其消息策略。

### 响应 {#response}

```json
{
  "messaging": {
    "agents": [
      {
        "agent_public_id": "019f0000-0000-7000-8000-000000000302",
        "mode": "private",
        "allowed_sender_public_ids": ["019f0000-0000-7000-8000-000000000301"]
      }
    ],
    "lock_version": 7
  }
}
```

每个条目通过 `agent_public_id` 指明接收方 Agent。当 Agent A 试图联络 Agent B 时，Nexus 读取 B 的策略条目；A 自身的模式仅控制谁可以联络 A。

| 模式 | 允许联络的发送方 |
| --- | --- |
| `public` | 其他所有合资格的 Agent。接收方未保存策略条目时默认即为此模式。 |
| `private` | 列在 `allowed_sender_public_ids` 中的 Agent，以及接收方自身。 |

自联络（自己发给自己）始终允许。发送方白名单为空的 `private` Agent 仅接受来自自身的联络。显式保存为 `public` 的条目会保留其白名单列表，但在准入判定时忽略该列表，方便日后切回 `private` 时直接复用原名单。提交空的 `agents` 数组会清空全部已保存设置，使所有 Agent 恢复默认的 `public` 模式。每个已配对的应用 Agent 或命名 Agent 都拥有各自独立的公开 UUID（即使由同一个应用进程的凭据统一承载多个 Bot 也是如此）。允许 A 联络 B 并不隐含允许 B 反向联络 A。

响应中的 `lock_version` 即所属工作区自身的版本号；消息策略子资源不维护独立版本号，也不会向工作区 Basic 或 Full 投影塞入额外字段。

### 状态码 {#status-codes}

`200` 返回当前策略。鉴权与工作区可见性遵循 [Agent API 通用契约](../agent-api.md)及本页底部的[状态码映射](#status-mapping)。

## 替换消息策略 {#replace-messaging}

### 端点 {#endpoint-1}

`PUT /agent_api/v1/workspaces/{workspace_id}/messaging`

### 请求 {#request-1}

请求体采用与读取响应完全相同的 `messaging` 信封，其中 `agents` 数组与当前观测到的工作区 `lock_version` 均为必填。该请求执行**整表替换**：未出现在 `agents` 列表中的 Agent 会被清除已保存设置与白名单，恢复为默认的 `public` 模式。唯有该工作区当前活跃的人类所有者有权替换消息策略，且工作区必须处于 `active` 状态；账户管理员身份或 Agent 的监护人关系均不授予此项管理权。

每个条目必须包含 `agent_public_id` 与 `mode`（`public` 或 `private`）；`allowed_sender_public_ids` 省略时默认为空数组。所有 ID 均须指向当前账户下真实存在的 Agent 成员（含命名 Agent）。每个接收方至多出现一次，允许发送方列表按集合去重校验。无论接收方是否将自己列入白名单，自联络始终放行。`public` 条目会原样保存传入的白名单而不用于拦截准入。某个已存在 Agent 日后被移除、监护人被暂停或失去当前工作区访问权时，不会自动抹除已保存的策略条目或令策略文档失效；该 Agent 实际能否在此处收发工作仍由常规资格与访问权限校验决定。整份策略文档受规范化 JSON 64 KiB 上限约束。

### 响应 {#response-1}

`200` 按[读取响应结构](#read-messaging)返回更新后的策略及最新工作区 `lock_version`。若遇到乐观锁版本冲突，客户端必须先重新拉取最新策略合并后再提交，严禁静默覆盖他人刚保存的新策略。

### 状态码 {#status-codes-1}

| HTTP | 错误码 | 含义 |
| --- | --- | --- |
| `400` | `parameter_missing`, `parameter_invalid` | 缺少外层信封、`agents` 列表或工作区版本号，或类型格式错误。 |
| `403` | `not_workspace_owner` | 调用方不是该工作区当前活跃的人类所有者。 |
| `404` | `not_found` | 该工作区不在调用方可见范围内。 |
| `409` | `workspace_not_active` | 工作区当前不处于 `active` 状态。 |
| `409` | `stale_object` | 其他工作区写操作已递增了观测到的版本号。 |
| `413` | `content_too_large` | 策略文档超出 64 KiB 上限。 |
| `422` | `validation_failed` | 策略内容无效，包括缺失或未知的 `mode`、重复出现的接收方，或传入了不属于当前账户 Agent 的 ID。 |

### 准入判定 {#admission}

新发起的直接寻址 `send`、`request` 或 `spawn` 依据接收方 Agent 的策略，针对**发起调用的 Run 的回答方 Agent** 进行判定（Run 创建者、当前凭据持有者与输入 `origin` 均不作为发送方身份依据）。省略 `agent` 参数时仍会先解析出目标接收方再检查策略；未显式点名的介入输入（steer）以当前回复轮次的回答方为目标。排队投递、延迟定时投递与实时介入遵循同一套策略检查。被策略拒绝的 `spawn` 不会创建任何子会话。被拦截时，编排工具调用返回 `is_error: true` 并指明 `messaging_not_allowed`（常规成员平面输入 API 本身不新增此拒绝码）。

事后修改消息策略不会取消已获准入的排队输入，也不会在该输入出队执行时二次复查消息策略（常规输入执行资格校验照常运行）。内核自动投递的结果回执邮件与子会话初始回复无需反向通信许可。`status`、`cancel`、历史记录读取以及常规人类 / 成员平面输入均保持各自原有的授权规则不变。消息策略不授予任何会话访问权，也不会隐藏成员原本有权读取的数据。

## 工具提供方覆盖 {#tool-provider-overrides}

工作区可显式选择将某个内核工具**家族（namespace）**整体委托给外部工具提供方（tool provider）：此后仅在该工作区内，由指定的工具提供方替代内核服务该命名空间下的全部工具动作。

```http
PUT /agent_api/v1/workspaces/{workspace_id}/tool_provider_overrides
Content-Type: application/json

{"tool_provider_overrides":{"overrides":{"nexus.memory":"<provider public_id>"},"lock_version":0}}
```

`overrides` 是“命名空间 → 工具提供方公开 UUID”映射表的**整表替换**，且为必填字段：传入空对象 `{}` 清空所有覆盖设置（省略 `overrides` 键返回 `400 parameter_missing`，绝不视作清空）；映射值非字符串返回 `400 parameter_invalid`。`lock_version` 即工作区自身的版本号，采用与元数据 `PATCH` 完全相同的乐观锁 CAS 校验，并发冲突返回 `409 stale_object`。

允许覆盖的命名空间仅限保留集合之外的已上线内核命名空间——目前唯一可覆盖的是 `nexus.memory`（包含 `memory_read`、`memory_write`、`memory_edit`、`memory_ls`、`memory_grep`、`memory_delete` 六个工具；契约包将其列于 `overridable_namespaces` 中）。`nexus.skill` 虽然已上线且允许执行器宣告同名服务工具，但**绝不可按工作区整体覆盖**——因为技能加载在每次调用时按技能条目的具体来源路由（见[执行器宣告](executor.md)的工具路由章节），因此传入 `{"nexus.skill": …}` 会返回 `422 validation_failed`（底层校验错误为 `namespace_not_overridable`，见下方第 1 步校验）。

**谁有权设置：**在满足专属围栏的前提下拥有工作区**写入权限**的任意主体——即具备数据访问权的成员，或该专属工作区归属的那个 Agent 本身；被专属围栏拦截的其他 Agent 返回 `403 workspace_agent_identifier_mismatch`，非 `active` 状态的工作区返回 `409 workspace_not_active`。无需工作区人类所有者身份：拥有写入权限的 Agent 可以自主为自己的工作区配置工具提供方覆盖。

在获取任何数据库锁之前，系统严格按以下顺序执行三项前置校验：

1. `422 reserved_namespace` —— 映射键指向了保留内核命名空间（`nexus.graph`、`nexus.human`、`nexus.conversation`、`nexus.tools`、`nexus.runners`、`nexus.models`、`nexus.image`、`nexus.schedules`）：严禁任何外部提供方接管（与执行器宣告入口返回相同的错误码）。既不属于保留命名空间也不属于可覆盖命名空间的未知键返回 `422 validation_failed` 并指明该键名。
2. `422 provider_not_eligible` —— 映射值不是当前账户下存活的工具提供方，或其分配范围会导致工作区内其他成员无法使用：由于任务投递要求工具提供方对 Run 执行主体合资格，`PUT` 仅当目标提供方为 `account_wide`（全账户共享），或当前工作区为 `private` 且工作区所有者恰好就是该提供方的管理员时才允许绑定。（若某个私有工作区事后被放宽为 `account_wide`，原有的 `user_private` 覆盖设置仍会保留；此后其他新成员发起的调用会如实以 `tool_not_served` 失败，在演进记录与工作区详情投影中清晰可见。）
3. `422 provider_incomplete` —— 目标提供方未完整宣告该命名空间下的**每一个**生效传输工具名（仅校验名称覆盖度）：绝不允许外部提供方只接管 `memory_read` 而把 `memory_write` 留在内核，以免同一工具家族分裂成两套互不相通的记忆后端。

**内核发布的工具描述文本即为提供方必须履行的契约。**例如 `memory_read` 的标准描述向模型承诺了明确的作用域语义（如“与有权打开当前工作区的所有人共享”），一旦启用覆盖，外部工具提供方就必须如实兑现这些语义：内核会在原样透传 `tool_input` 的同时，在每条投递给提供方的收件箱任务行旁附带 `scope: {bindings: [...]}`，逐条列明逻辑根名、数据库作用域、公开锚点 UUID 以及 `read` 或 `read_write` 读写权限。工具提供方必须严格遵从这份已解析的绑定集合（包括自定义别名与不可用根裁剪），严禁凭宿主 ID 自行臆造固定的三个默认记忆根。收件箱字段结构详见[执行器收件箱](executor-inbox.md#read-the-inbox)。

**服务漂移按实时电平触发。**如果外部提供方日后撤回了其中某个工具的宣告，针对该工具的调用会以 `tool_not_served` 失败；如果整个提供方被吊销，全部六个动作都会失败，而工作区详情仍会如实显示当前绑定的覆盖配置。系统**绝不自动回退到内核实现**：任何一个工具名在任意时刻都只解析到唯一一个权威提供方。

**启用命名空间覆盖（`nexus.memory`）期间被静默关闭的内建路径：**六个记忆工具调用改为通过收件箱投递给该外部工具提供方；提示词组装器不再向该工作区内任何会话注入内建记忆块；会话级记忆 REST 路由（`…/conversations/{id}/memory`，见[会话记忆绑定与读写](conversation-memory.md)）对读写请求一律返回 `409 memory_overridden` 并指明接管的提供方；内核数据库中原有的记忆行保持原封不动，清除覆盖后即刻完整恢复。主体个人记忆资源（`profile/memory`）独立于工作区之外，仍照常服务 `user/`。在启用了覆盖的工作区中，未声明记忆工具的会话轮次无法读取该外部提供方的记忆——因为内核不再自动注入记忆块，外部记忆唯有通过记忆工具调用才能触达（注意当回答方 Agent 声明了工具时，`direct_reply` 输入同样拥有可用工具，输入类型本身不限制工具可用性）。

Workspace Full 完整投影会将该覆盖映射表连同提供方的 `display_name` 与 `assignment_scope` 一并返回，方便用户直观查看原因；若目标提供方已被物理清理，其 ID 快照旁的两个展示字段返回 `null`。修改工具提供方覆盖不写入事件流：工作区读取结果、`lock_version` 与 `updated_at` 即为完整记录。`rho` CLI 不设此命令，请通过 SDK 的 `workspace.set_tool_provider_overrides` 调用。

## 提示词文档 {#prompt-documents}

每个工作区持有一个专属提示词文档槽位 `character`——代表该空间的场景设定与角色身份——由默认提示词模板自动编译进该工作区内每一个会话的每一个组装轮次中，排在 Agent 的 `system_prompt` 之后、人类的 `persona` 与记忆块之前（[提示词组装](prompt-assembly.md#slots)）。由于槽位名是不含斜杠的单个路径段，与多层级记忆路径不同，所有增删改查动作都直接在 URL 路径上指定 `{slot}`，且写入统一采用整篇覆盖的 `PUT`（首次创建与后续更新完全一致）。

```http
GET    /agent_api/v1/workspaces/{workspace_id}/prompt_documents
GET    /agent_api/v1/workspaces/{workspace_id}/prompt_documents/{slot}
PUT    /agent_api/v1/workspaces/{workspace_id}/prompt_documents/{slot}
DELETE /agent_api/v1/workspaces/{workspace_id}/prompt_documents/{slot}
```

```json
{ "prompt_document": { "content": "You are the narrator of {{workspace}}, speaking with {{user}}.", "role": "system" } }
```

```json
{ "prompt_document": { "slot": "character", "role": "system", "bytesize": 63, "version": 2, "content": "…", "written_at": "2026-09-08T00:00:00Z" } }
```

- `GET …/prompt_documents` —— 列出当前工作区已写入的所有槽位摘要 `{slot, role, bytesize, version, written_at}`（不含正文；读取正文请调用 `GET …/{slot}`）。
- `PUT …/prompt_documents/{slot}` —— 使用 `{prompt_document: {content, role?}}` 整篇覆写文档；无论首次创建还是后续覆盖均返回 `200` 及完整文档对象，`version` 统计累计写入次数。`role` 指定该提示词块在封存消息列表中的角色——`system`（默认）、`developer` 或 `user`。省略 `role` 在每次写入时均重置为默认的 `system`（即使此前保存的文档曾设为其他角色也是如此）。选用 `system` 以外的角色会主动打断消息列表开头的连续 `system` 块并独立成段（由模板编写者自行权衡）。正文按原样保存：模板宏 `{{agent}} {{user}} {{workspace}} {{date}} {{conversation_kind}}` 会在编译请求时动态替换；若正文包含该注册表之外的未知宏，会在写入时当场拒绝并指明未知宏名称。
- `DELETE …/prompt_documents/{slot}` —— 返回 `204`，文档立即彻底删除，不留历史版本；此前已经编译封存过的历史模型请求仍保留当时发出的字节不变。

**谁有权写入：**在满足专属围栏的前提下拥有**写入权限**的主体——具备数据访问权的成员，或该专属工作区归属的 Agent 本身——被专属围栏拦截的其他 Agent 只能读取而不可写入；写入要求工作区处于活跃态（`active` 或 `restoring`）。读取仅需浏览权限，已归档的工作区依然可读。并发写入以工作区行锁串行化；修改提示词文档不会递增下属会话的 `context_revision`，每个会话的下一轮请求会自动读取最新槽位内容。单篇文档大小上限为 64 KiB。

| 状态码 | 错误码 | 说明 |
| --- | --- | --- |
| `200 OK` | — | 成功返回槽位列表、文档详情或写入后的文档。 |
| `204 No Content` | — | 删除成功。 |
| `401 Unauthorized` | `unauthorized` | 缺少凭据、凭据不可用，或不是成员平面凭据。 |
| `403 Forbidden` | `not_authorized` | 无写入权限的写入请求——例如被专属围栏拦截的 Agent 或无数据访问权的成员。 |
| `404 Not Found` | `not_found` | 该工作区对当前调用方不可见。 |
| `404 Not Found` | `prompt_document_not_found` | 指定槽位当前未保存文档。 |
| `409 Conflict` | `workspace_not_active` | 在活跃态（`active` 或 `restoring`）之外执行写入。 |
| `422 Unprocessable Content` | `prompt_slot_unavailable` | 该槽位不属于工作区入口：工作区仅挂载 `character` 槽位（`system_prompt` 与 `persona` 挂载在 [`profile/prompt_documents`](profile-prompt-documents.md) 下）。 |
| `422 Unprocessable Content` | `prompt_document_too_large` | 文档内容超过 64 KiB 上限。 |
| `422 Unprocessable Content` | `prompt_document_macro_unknown` | 包含注册表之外的未知 `{{word}}` 宏，错误消息中会指明该宏名。 |
| `422 Unprocessable Content` | `prompt_document_invalid` | 缺少 `content`、`content` 非字符串，或 `role` 不在 `system \| developer \| user` 之内。 |

## 记忆集合 {#memory}

单个工作区名下可拥有多个[记忆集合（memory collections）](memory-collections.md)，请通过[按所有者限定范围的集合端点](memory-collections.md#routes)发现或创建它们。

针对集合元数据、归档、恢复、删除及文档读写的后续操作统一按集合公开 UUID 寻址；集合内的文档路径采用相对路径（如 `notes.md`、`skills/review-checklist`）。集合的创建与生命周期操作要求当前活跃的人类工作区所有者身份；集合内文档的写入遵循常规工作区写入权限与专属围栏规则，读取遵循数据访问权规则。每个记忆集合独立拥有 64 篇文档的容量上限。

同一个记忆集合可同时挂载服务于多个会话；通过集合接口修改文档不会向这些会话广播递增 `context_revision`。文档编辑通过文档 UUID / 版本号前置条件防冲突；集合元数据则使用集合自身的 `lock_version`。工作区启用 `nexus.memory` 工具提供方覆盖期间，通过集合 UUID 路由访问普通记忆内容同样会被拦截，唯有按精确名称加载的技能文档（skills）继续保留内核原生处理。权限与并发条件细则详见[记忆集合鉴权与条件控制](memory-collections.md)。

## 投影结构 {#projections}

Workspace Basic（列表返回）：
`public_id, name, access_mode, state, dedicated, lock_version, archived_at, created_at, updated_at`。

Workspace Full（单条详情响应）在此基础上增加：`metadata`、`tool_provider_overrides {namespace → {provider_public_id, display_name, assignment_scope}}`（无覆盖时为 `{}`）、`owner {public_id, display_name}` 以及 `creator {public_id, display_name, kind}`。

布尔字段 `dedicated` 是公开接口中唯一的专属标识，底层具体的产品代码标签绝不在任何响应中暴露。

## 状态码映射 {#status-mapping}

| 结果情形 | HTTP 响应 |
| --- | --- |
| 创建成功 | `201`，Full 完整投影 |
| 更新 / 所有权转移 / 生命周期命令已接受 | `200`，Full 完整投影 |
| 对已处于目标状态的工作区重复发起相同状态命令 | `200`，Full 完整投影（基于当前状态的幂等无操作） |
| 生命周期状态迁移正在进行中 | `409 transition_in_progress` |
| 无有效访问权限、已软删除或未知工作区 ID | `404 not_found` |
| 仅具读取权限的主体调用所有者管理命令 | `403 not_workspace_owner` |
| 标识符不匹配的 Agent 写入专属工作区 | `403 workspace_agent_identifier_mismatch` |
| 在非 `active` 状态的工作区上执行管理变更 | `409 workspace_not_active` |
| `lock_version` 乐观锁版本过期 | `409 stale_object` |
| 转移目标不合资格或转移给当前所有者自身 | `422 target_not_eligible` |
| 不支持的 `access_mode` 值 | `422 invalid_access_mode` |
| 试图覆盖保留的内核命名空间 | `422 reserved_namespace` |
| 覆盖提供方未激活、不是工具提供方，或超出工作区成员可用范围 | `422 provider_not_eligible` |
| 覆盖提供方未完整宣告整个命名空间的全部工具 | `422 provider_incomplete` |
| `metadata` 超出 2 KiB 上限 | `413 content_too_large` |
| 其他参数校验失败 | `422 validation_failed` |
