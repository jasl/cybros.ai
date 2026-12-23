---
description: "执行器传输平面的引导自检读取、三种执行器类型、在线状态、工具调用路由、可寻址执行器发现、已服务工具宣告以及产物捕获。"
---

# 执行器宣告（Executor）

执行器资源是传输平面的引导自检读取：进程借此询问**自己是哪一个投递地址**。凭据本身即指明地址，无需提交任何参数。响应中包含应用所属的 Agent、注册类型以及服务角色，便于客户端校验独立提供的 API 密钥。这些都是注册事实：收件箱中的每一行任务都会单独冻结该项工作所使用的 Agent 权限主体。独立 Runner 不持有任何成员凭据——它是一台机器而非权限主体——因此执行器平面本身是自洽且完备的。

用于从该地址领取工作的收件箱详见[执行器收件箱](executor-inbox.md)；在单次认领下发起的子操作详见[任务级子操作](executor-operations.md)。

## 路由 {#routes}

```http
GET  /agent_api/v1/executor
PUT  /agent_api/v1/executor/announcement
POST /agent_api/v1/executor/uploads
GET  /agent_api/v1/executors
GET  /agent_api/v1/executors?role=runner
GET  /agent_api/v1/executors/{public_id}
```

前三条路由接受执行器传输凭据（executor-transport credential）。后三条 `executors` 发现路由接受成员凭据（member credential）：它们回答的是权限主体的问题，而非投递地址的问题。

## 获取当前凭据对应的执行器 {#get-this-credential-s-executor}

### 端点 {#endpoint}

```http
GET /agent_api/v1/executor
```

### 鉴权 {#authentication}

仅接受执行器传输凭据。成员凭据会以 `401` 被拒绝，正如传输凭据在 [Profile](profile.md) 上会被拒绝一样。当令牌本身、刷新谱系或所属地址被吊销，令牌过期，或凭据纪元（epoch）推进将其取代时，传输凭据即停止生效；系统绝不会通过复用成员凭据检查来拦截传输凭据。

移除某个 Agent 会同步围栏拦截其成员凭据，并推进其 `agent` 地址的凭据纪元：该地址本身保持 `active` 且保留相同的公开 ID，但旧传输凭据会立即返回 `401`（包括针对此前已认领任务提交结果）。相关运行中工作会被异步强制停止，移除接口不会等待其排空。独立 Runner 的地址与凭据不会因 Agent 被移除而吊销，但相关 Run 中的任务可能会随该 Run 的强制停止一并取消。

处于非活跃状态的 Agent 即使遇到由活跃人类发起的轮次，其 `agent` 地址也不会再收到新的工具调用、追问（ask）或审批通知：缺少合格提供方的工具会以 `tool_not_served` 失败，而追问与审批仍保留在成员平面的人类入口等待处理，直至所属 Run 停止。恢复（Restore）操作无需等待异步清理完成即可重新开放资格；它既不会复活旧凭据，也不会恢复已停止的工作。通过设备码流程（Device Flow）重新连接会在保留的原地址上签发全新凭据。

移除起控制作用的人类成员会触发受管资源关停协议（managed-resource shutdown protocol）：准入立即关闭，有界异步收敛逐步停止受管工作，随后每项资源各自确认其关停世代。人类成员的 `managed_resource_shutdown_generation` 必须与执行器的 `applied_human_shutdown_generation` 相等，方可恢复新工作准入；该确认独立于受托管 Agent 的 `applied_steward_shutdown_generation`。收敛分两轮推进：第一轮在每个 Run 的锁下，将所有发往该执行器且尚未被认领的收件箱行标记为失败——`status: failed`、`error.key: executor_revoked`（结构与启动时的 `tool_not_served` 一致）——并按任务自身的 `on_failure` 策略生效：`absorb` 成员所在的并发扇出继续运行，`propagate` 行跳过后续依赖节点，`halt` 行挂起整个 Run 等待人工执行 `retry` 或 `abandon`。因等待审批而挂起的任务则会清除其执行器地址，仅保留工作区写入者的成员面审批入口。周期性挂起清扫任务（park sweep）会按有界批次执行上述状态转换（包括处于暂停状态的 Run，其常规截止时间在暂停期间仍保持冻结）。第二轮中，仅当不再有任何发往该执行器或被该执行器认领的未结任务行时，执行器才会完成确认并推进自身纪元；只要仍有未结工作，本轮即返回 `work_pending` 并留待下一次唤醒重试，而已认领的任务行在其传输凭据仍然有效期间按各自的截止时间与副作用画像正常结算。工具提供方池中的任务行不指名具体执行器，因此不会被此类清理取消；除非其所属 Run 停止，否则它会留在池中供其他合格提供方认领。显式吊销执行器地址会同步拦截传输凭据，并在事务提交后唤醒同一清扫流程。

该接口无查询参数，也无请求体参数。

### 响应 {#response}

```json
{
  "executor": {
    "public_id": "01900000-0000-7000-8000-000000000002",
    "kind": "agent",
    "status": "active",
    "display_name": "MacBook Pro",
    "credential_epoch": 1,
    "agent_public_id": "01900000-0000-7000-8000-000000000001",
    "registration_identifier": null,
    "assignment_scope": null,
    "service_roles": ["agent", "runner"]
  },
  "measured_at": "2026-07-25T00:00:00Z"
}
```

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `executor.public_id` | UUIDv7 字符串 | 该投递地址的公开标识符，在地址存续期内稳定不变 |
| `executor.kind` | 字符串 | `agent`（Agent 的当前地址）、`runner`（逻辑 Runner 注册）或 `tool_provider`（按名称提供工具并从池中认领任务的类 Runner 注册） |
| `executor.status` | 字符串 | `active` 或 `revoked` |
| `executor.display_name` | 字符串 | 客户端连接时为自己指定的显示名称 |
| `executor.credential_epoch` | 整数 | 当前权限纪元。胜出的替代连接会推进该值，并将携带旧纪元的所有凭据拦截在外。 |
| `executor.agent_public_id` | UUIDv7 字符串或 `null` | 应用地址所属的 Agent；对于独立 Runner 或工具提供方为 `null` |
| `executor.registration_identifier` | 字符串或 `null` | 不透明、非机密的机器注册标识符；应用地址为 `null` |
| `executor.assignment_scope` | 字符串或 `null` | 机器的 `user_private` 或 `account_wide` 分配范围；应用地址或已退役旧私有注册为 `null` |
| `executor.service_roles` | 字符串数组 | 当前在该地址上已宣告的服务角色 |
| `measured_at` | 字符串 | 生成该快照块的时间戳 |

### 状态码 {#status-codes}

| 状态码 | 错误码 | 说明 |
| --- | --- | --- |
| `200 OK` | — | 返回当前投递地址描述 |
| `401 Unauthorized` | `unauthorized` | 凭据缺失、不可用，或不是执行器传输凭据（例如传入了成员 Bearer、纪元已被拦截的凭据，或已吊销的 Runner 凭据） |
| `429 Too Many Requests` | `rate_limited` | 调用方速率配额或源 IP 兜底配额已耗尽；`Retry-After` 为整数秒 |

## 不同执行器类型的地址语义 {#what-the-address-means-for-each-kind}

三种类型的行为方式完全一致，因为每个逻辑注册在同一时刻至多拥有一个未吊销的当前地址与配对关系。此处受理的请求携带指明某一个此类地址的传输凭据。这并不证明只有一个物理进程持有该凭据：复制出去的凭据无法区分且不受支持，IP 地址或 `User-Agent` 也绝不会作为身份键。同一逻辑注册不存在可供比对的第二个当前地址；本资源描述的就是向该凭据派发工作的目标地址。

### Agent {#agent}

在所属 Agent 存续期间，这是其唯一未吊销的地址。通过 OAuth 再次连接同一个 Agent 会重新配对这同一个地址——保持相同的 `public_id`——并推进 `credential_epoch`，从而使前一台设备持有的凭据立即失效。为该地址额外签发静态 API 密钥则会保留当前纪元及已有密钥。若地址经历了终态吊销，此后的新连接将创建一个具有全新公开 ID 的新地址，而不会复活已吊销的历史记录。

当应用身份与其声明的[命名 Agent](profile-agents.md)在同一位人类负责人名下均处于活跃状态时，该应用地址也会同时服务这些命名 Agent。每项任务仍将该命名 Agent 保留为自身的执行主体，各自拥有独立捕获的工具集、审批策略、记忆与会话范围。每次认领新任务及执行任务级子操作时都会重新校验这一托管关系。移除或转移某个命名 Agent 定义不会吊销父级应用的凭据。共享传输通道也不会导入父级应用的私有记忆或已宣告的技能文档。

应用还可以在同一地址上额外宣告 `runner` 服务角色，与 `agent` 服务角色共享同一个 UUID、凭据纪元、传输凭据、收件箱和在线状态。其所属 Agent 及合格的命名 Agent 可以将该 UUID 选作 Runner 目标；其他应用即使归属同一位人类负责人也无权使用它。工具命名空间按服务角色严格隔离。撤回 `services.runner` 会关闭新的 Runner 准入，而已认领的任务仍保留原有的结算路径；重新恢复该角色无需重新配对。转移应用 Agent 的人类负责人会同时变更两项服务角色的控制方，但不会转移操作系统访问权或部署控制权。

### Runner {#runner}

由 `(account_id, manager_id, registration_identifier)` 唯一标识的一条持久化逻辑注册。每个键至多拥有一个未吊销的当前地址；`assignment_scope` 不属于身份键的一部分。程序端提供一个稳定且非机密的安装标识符（通常为产品常量加上首次启动时持久化的实例标识）并在重连时复用同一标识符；不同安装实例使用不同的标识符。Nexus 将整段字符串视为不透明标识，无需人工手动输入。当该键下已有未吊销地址时，连接操作会重新配对该地址并围栏拦截旧设备；若尚无未吊销地址，则创建新地址。

独立 Runner 按照其创建时冻结的分配范围（`assignment_scope`）服务合格主体：

- `user_private`：仅接纳其管理者人类本人，以及该人类所负责（steward）的各个 Agent。
- `account_wide`：接纳整个 Account 内所有合格主体。

浏览器在全新注册时选定分配范围；重新配对会原样保留该范围。唯有在终态吊销之后重新发起全新注册，才允许重新选择范围；系统不提供修改范围的命令。暂停 `account_wide` Runner 的管理者不会改变其分配范围；移除该人类成员则会触发上文所述的关停世代围栏。

### 工具提供方（Tool provider） {#tool-provider}

在设备码流程的机器分支上以 `executor_kind: tool_provider` 连接的类 Runner 注册：拥有一位人类管理者、在浏览器授权连接时选定的分配范围、纯传输平面凭据以及与 Runner 相同的重配对规则。它与 Runner 共享同一套逻辑注册键，且该键不区分机器类型——同一键在两种机器类型间至多只能有一个活跃地址——因此工具提供方必须使用自己独立的标识符，其类型与分配范围一样在创建时冻结；若针对已有活跃键在重配对时请求另一种机器类型，连接将被拒绝。它同样支持 `user_private` 与 `account_wide`，准入资格规则与独立 Runner 完全一致。

两者的区别在于寻址方式：工具提供方绝不会成为会话的默认 Runner，而是按其宣告的工具名称从池中认领工作（见下文“工具调用的路由去向”）。保留的内核命名空间在所有类型的宣告入口处均会被拒绝；可覆盖的内核工具名称（目前为记忆工具族的报文拼写形式）允许被接纳并存储，一旦某个工作区通过 `PUT …/workspaces/{id}/tool_provider_overrides` 显式启用覆盖，调用就会路由给该提供方。

## 在线状态（Presence） {#presence}

在线状态仅供界面展示，绝不作为准入或路由门槛。执行器描述、任务读取结果中的 `addressed_to` 以及成员控制台都会在 `last_seen_at` 与 `connected_at` 旁展示 `presence`：

| 值 | 含义 |
| --- | --- |
| `online` | 执行器的收件箱订阅正建立在正常响应服务端心跳 ping 的连接套接字上 |
| `offline` | 当前无活跃打开的订阅，但存在历史接触采样记录 |
| `not_yet_seen` | 该地址从未联系过 Nexus |

在线标记在订阅建立与断开的边缘写入：新连接会覆盖旧连接的标记，旧连接关闭绝不会擦除新连接的标记，每次凭据纪元推进或终态吊销都会清空标记。哪些标记仍然存活由数据库判定：每条标记都记录了写入它的 Nexus 进程，每个承载套接字的进程通过 10 秒一次的内部心跳维持其 `nexus_servers` 行存活，唯有当所属进程心跳在 30 秒以内时，标记才呈现为 `online`。进程优雅退出会立即删除其 `nexus_servers` 行，名下标记即刻变为 `offline`；异常终止进程的标记会在 30 秒内自然过期；任何节点启动都不会误删兄弟节点的标记。纯 HTTP 轮询模式的执行器即使正在执行工作，其 `presence` 也会显示为 `offline`。执行器发现接口仅按资格过滤，绝不按在线状态过滤；`rho status` 则直接输出其本地各平面的真实状态。

## 工具调用的路由去向 {#where-a-tool-call-goes}

显式编排的 Runner 步骤携带 `route: { "kind": "runner", "runner_executor_public_id": "<uuid>" }`。省略该 UUID 会在受理时解析会话当前的默认 Runner；若会话未设置默认 Runner，则以 `runner_target_required` 拒绝。生成的任务即使处于等待、审批挂起、重试或目标 Runner 已不再提供该工具的状态，也会始终暴露 `target: { executor_public_id, display_name? }`。目标缺失或失去资格会显式报错失败，绝不会由另一台 Runner 顶替接手。`addressed_to` 描述当前投递去向，`claimed_by` 描述实际认领方；两者都不会篡改受理时确定的 `target`。

面向模型的工具声明将可调用名称及 Schema 与底层投递路由解耦：

```json
{
  "type": "function",
  "function": { "name": "remote_read", "parameters": { "type": "object" } },
  "route": { "kind": "runner", "runner_executor_public_id": "<runner UUID>", "tool_name": "read" }
}
```

每条带路由的声明都指明具体的 Runner 与其所服务的工具名，因此两台 Runner 可以将各自不兼容的 `read` Schema 暴露为不同的模型可调用名称。模型供应商仅收到可调用函数 Schema；Nexus 保留路由元数据，并在派发给指定 Runner 时将其还原为底层所服务的 `tool_name`。后续续航子任务会继承这些声明，且不能替换其目标。

在未指定 Runner 路由的情况下，内核工具（如 `delegate_task`、`ask`、`memory_*`）直接在内核中执行，唯独工作区已显式配置覆盖的命名空间会投递给该工作区选定的工具提供方。其余工具名优先投递给声明方 Agent 自身已宣告的地址，其次投递给合格的工具提供方池。提供方池中的认领依然保持排他性。Runner 的工具宣告绝不会仅凭裸工具名形成隐式兜底路由。

`skill` 调用遵循受理时锁定的技能来源（包含其所属执行器与源名称）：冻结的技能目录记录了每篇文档归属哪台 Runner 或哪个 Agent，而内核记忆技能则固定保留其集合 UUID 与文档 UUID（包括渠道发言人及显式选定的人类记忆源）。事后更改默认设置不会改变已锁定的技能来源。

工具与技能文档均按 `(executor UUID, role, name)` 三元组查找；应用侧声明的同名工具无法满足针对 Runner 角色的认领请求。挂起任务的截止时间依次优先取编排时指定的 `timeout_ms`、执行器宣告中的超时值，最后回退至内核默认值。工具参数始终作为执行器自行解析的载荷原样透传。

同一次 Run 可以受理发往多台不同 Runner 的任务。可空的默认 Runner 仅在编排步骤省略目标时生效，修改默认 Runner 绝不会迁移已受理的工作。执行器资格会在受理时及实际投递前双重校验；在线状态与就绪状态绝不会触发自动改派给其他目标。面向模型的环境快照、工具声明与技能来源在整个已受理执行期间保持冻结。

## 发现可寻址的执行器 {#discover-addressable-executors}

### 端点 {#endpoints}

```http
GET /agent_api/v1/executors
GET /agent_api/v1/executors?role=runner
GET /agent_api/v1/executors/{public_id}
```

属于成员平面：这是本页中唯一接受成员 Bearer 凭据的接口组，因为它回答的是权限主体的问题——当前调用主体可以寻址哪些执行器：是挑选一台 Runner（在创建会话时传入 `default_runner_executor_public_id`，或通过 `…/default_runner` 修改后续默认 Runner），还是查看有哪些工具提供方池可供其使用。它在账户层级与 `tools`、`models` 并列。

### 请求 {#request}

列表返回对当前操作主体合格的地址：状态为 `active`、凭据就绪、未处于关停挂起状态，且符合应用所有权或机器分配范围准入。应用地址对其所属 Agent 及合格的命名 Agent 可见。尚未签发凭据或已吊销的记录绝不会出现在列表中。

`kind` 用于按注册身份过滤：`agent`、`runner` 或 `tool_provider`。`role` 使用同样的三个枚举值按当前已宣告的服务能力过滤。两个过滤条件取交集；省略则不施加对应过滤。使用 `role=runner` 可发现所有合格的运行环境（包括宣告了 Runner 能力的应用地址）。未知过滤值返回 `400 parameter_invalid`。

### 响应 {#response-1}

```json
{ "executors": [ { "public_id": "…", "kind": "runner", "display_name": "…", "status": "active", "assignment_scope": "user_private", "agent_public_id": null, "service_roles": ["runner"], "services": { "runner": { "tools": [], "documents": [], "environment": {} } }, "presence": "online", "last_seen_at": "…", "connected_at": "…" } ] }
```

单条读取接口返回 `{ "executor": { … } }`，对于无权访问或不存在的 ID 统一隐藏并返回 `404`。

| 字段 | 说明 |
| --- | --- |
| `agent_public_id` | 应用地址所属的 Agent UUID；其他类型为 `null` |
| `service_roles` | 当前出现在 `services` 中的角色列表 |
| `services.<role>.tools` | 已宣告的 `{ name, effect_profile, timeout_ms?, description?, input_schema?, mcp? }` 条目列表 |
| `services.<role>.environment` | 该角色的不透明环境快照对象 |
| `services.<role>.documents` | 该角色已宣告的 `{ name, description }` 技能文档列表 |
| `presence`、`last_seen_at`、`connected_at` | 仅供展示的观测字段；绝不用于自动挑选执行器 |

## 宣告当前执行器提供的服务 {#announce-what-this-executor-serves}

### 端点 {#endpoint-1}

```http
PUT /agent_api/v1/executor/announcement
```

属于执行器平面，使用与 `GET /executor` 相同的传输凭据。该操作对当前地址的 `services` 映射执行**全量替换**：每次更新都必须包含当前进程仍在提供的全部服务角色，而非按单角色做增量补丁。响应体与 `GET /executor` 返回的执行器描述完全一致；已服务工具列表、环境快照与技能文档不会在此接口回显——请通过成员平面的发现接口读取它们。

### 请求 {#request-1}

```json
{
  "services": {
    "agent": {
      "tools": []
    },
    "runner": {
      "tools": [
        {
          "name": "bash",
          "effect_profile": {
            "kind": "write",
            "destructive": true,
            "effect_scope": "open",
            "idempotency": "none",
            "reconciliation": "none"
          },
          "timeout_ms": 120000,
          "description": "…",
          "input_schema": {
            "type": "object"
          }
        }
      ],
      "environment": {
        "root": "/home/runner",
        "platform": "…",
        "fragments": [
          {
            "extension": "…",
            "text": "…"
          }
        ]
      },
      "documents": [
        {
          "name": "workspace-tools",
          "description": "…"
        }
      ]
    }
  }
}
```

| 字段 | 规则 |
| --- | --- |
| `services` | 必填对象，整块全量替换。应用地址必须包含 `agent`，且可选包含 `runner`；机器注册仅允许包含其自身的注册角色；包含其他角色将被拒绝。 |
| `services.<role>.tools` | 必填数组；传 `[]` 清空该角色的工具列表。每个提供服务的工具名对应一个条目。 |
| `services.<role>.tools[].name` | 所服务的工具名称。保留的内核命名空间会被拒绝（见下文）。 |
| `services.<role>.tools[].effect_profile` | 每个条目必填；严格使用内核的副作用词表——`kind`（`pure`、`read_only`、`write`）、`destructive`、`effect_scope`（`closed`、`open`）、`idempotency`（`intrinsic`、`keyed`、`none`）、`reconciliation`（`none`、`lookup`）——即 `GET /agent_api/v1/tools` 所发布的闭合枚举值。 |
| `services.<role>.tools[].mcp` | 可选 `{server_key, tool_name}`，两字段均为精确的非空字符串，用于标识由执行器托管的 MCP 来源；执行器 UUID 提供其连接命名空间。此元数据本身不赋予任何权限或路由；带此标记的 MCP 工具必须显式声明路由，且会被排除在默认 Runner 自动导入之外。 |
| `services.<role>.tools[].timeout_ms` | 可选正整数；当编排调用未指定超时时间时作为默认截止时间。 |
| `tools[].description`、`tools[].input_schema` | 执行器对该工具的模型侧描述，采用 MCP `Tool` 结构：非空字符串与 `type: object` 的 JSON Schema 对象。原样存储，供从该 Runner 构建声明的 Agent 使用。内核绝不会根据它们自动推导声明，也绝不会用该 Schema 校验调用参数：工具声明属于模型事实并有其独立的写入方，而调用参数由 Runner 自行校验。若提供了这两个键但结构非法，请求会被拒绝。省略这两个字段宣告的工具仍可正常服务，但不会向任何模型公开描述——专门用于仅供人类操作端按需调用、绝不应暴露给模型的能力（如读取文件字节 `files_bytes`、读取进程日志 `process_log`）。 |
| `services.<role>.environment` | 内核从不解析的不透明文档——例如 rho 会发送 `{ root, branch, worktree, platform, fragments: [{ extension, text }] }`——由本接口全量替换（省略视作 `{}`），上限为 64 KiB（`executor_environment_bound`），可通过发现接口读回。它是静态快照，环境变化时需重新宣告。 |
| `services.<role>.documents` | 该执行器可按需为模型加载的带描述文档（如项目技能、整理成此结构的 MCP 提示词与资源），元素结构为 `{ name, description }`，全量替换（省略视作 `[]`）。`name` 遵循技能名称语法（`[a-z0-9]` 与单个连字符，最长 64 字符）；`description` 为非空字符串，上限 1024 字节；整个列表受 `envelope_bound` 约束。 |

任何由外部认领执行的工具均可使用[任务级子操作协议](executor-operations.md)，在其冻结上下文内受理子工作、观测子结果并发布自己的最终结果。等待期间保留常规的认领与取消所有者，并可通过 `extend` 续期截止时间；内核不会重放工具处理程序。

### 技能文档与 `skill` 工具 {#documents-and-the-skill-tool}

每个已声明的 Runner 技能可调用项仅贡献其指定 Runner 宣告的文档；非 Runner 技能可调用项则按照[记忆技能优先级](conversation-memory.md#skills)合并已宣告的 Agent 文档与所选记忆集合中的技能行。合并后带来源限定的技能目录会冻结在本次执行中。即时加载（eager）的技能可调用项会渲染进提示词组装的 `skills` 块；延迟加载（deferred）的技能可调用项则通过 `tool_search` 暴露目录。加载已宣告文档时，内核会向记录在案的所属执行器收件箱派发一条 `skill` 任务行（`tool_name: "skill"`、`tool_input: { name }`、`scope`），因此任何宣告了 `documents` 的执行器都必须同时在 `tools` 中宣告 `skill`（按来源路由的内核工具名）；否则加载其名下任何文档都会以 `tool_not_served` 失败。执行器将文档正文作为结果的 `content` 提交即可；若该文档名已不再持有，则返回常规错误结果（`skill_unknown: <name>`）。撤回文档宣告会在下一轮组装时从技能块中移除对应名称。

### 保留名称与可覆盖名称 {#reserved-and-overridable-names}

保留命名空间 `nexus.graph`、`nexus.human`、`nexus.conversation` 与 `nexus.tools` 的长短两种拼写形式（如 `delegate_task`、`nexus.graph.delegate_task`、`ask`、`spawn`、`tool_search`、`tool_call` 等）均归内核专有，在任何类型的执行器宣告中都会以 `422 reserved_namespace` 拒绝，绝不允许覆盖。

可覆盖的内核名称——即保留命名空间之外的现行内核工具名，目前仅限记忆工具族的报文拼写形式（`memory_read`、`memory_write`、`memory_edit`、`memory_ls`、`memory_grep`、`memory_delete`）——允许按宣告接纳并存储。其带点号的规范拼写（如 `nexus.memory.read`）会因名称格式校验而被拒绝：收件箱行的 `tool_name` 始终使用短报文拼写，因此只有该拼写能够被服务。接纳仅代表投递能力登记；内核名称寻址默认优先在进程内处理，在工作区显式启用该工具提供方覆盖之前，该宣告在任何类型的执行器上都处于静默不触发状态。

### 对已受理工作的影响 {#effect-on-accepted-work}

服务宣告用于描述可用能力与副作用画像。已受理的 Runner 目标会针对其指明的执行器校验；未显式路由的非内核工具调用则使用声明方 Agent 地址或合格的工具提供方池。在工作受理瞬间，Nexus 可通过 Agent 声明的工具来源导入所选 Runner 的精确模型 Schema。一旦受理，工具集即不可变：后续重新宣告绝不会合并进已受理的执行，也不会改变其 Schema。

### 重配对替换与在途工作 {#replacement-and-work-in-flight}

重新配对不会迁移上一纪元已经认领的工作：

- 已投递给该执行器但尚未认领的收件箱任务：新纪元可像普通任务一样正常认领；已被围栏拦截的旧纪元无法认领。
- 已被旧纪元认领的任务：新旧两个纪元都无法通过收件箱继续推进该任务。该任务行绝不会二次授予，而是在其自身截止时间到达后由清扫流程按工具的副作用画像收敛结算——具有可重放画像（`kind` 为 `read_only` 或 `pure`，或 `idempotency` 为 `intrinsic`）的结算为 `timed_out`（`tool_timeout`），其余类型结算为 `uncertain`（`tool_uncertain`）；而从未被认领的任务行无论画像如何，过期一律结算为 `timed_out`。任何任务都不会自动重新入队：要么由模型根据错误信封重新发起可重放调用，要么由人工执行 `retry` 重新派发。
- 所有者丢失后，已受理的子操作回执与观测事件依然持久保留，但不会重建丢失的处理程序或签发替代认领。
- 已经提交成功的结果持续有效，其后续落地流程无需旧设备参与即可继续完成。

在彻底失去传输平面权限后，旧宿主机必须立即停止领取新工作及跨越新的外部副作用边界，在安全检查点停止活跃处理程序，保留本地现场证据，且绝不能自动发起新一轮设备码授权流程。

### 状态码 {#status-codes-1}

| 状态码 | 错误码 | 说明 |
| --- | --- | --- |
| `200 OK` | — | 服务宣告已完成全量替换，返回当前执行器描述 |
| `400 Bad Request` | `parameter_missing` | 缺少 `services` |
| `401 Unauthorized` | `unauthorized` | 使用了成员 Bearer 凭据，或传输凭据不可用 |
| `422 Unprocessable Content` | `reserved_namespace` | 某条目使用了保留命名空间下的内核工具名（无论长短拼写）；错误消息会指明该命名空间，不做任何写入 |
| `422 Unprocessable Content` | `invalid_announcement` | 条目缺少 `effect_profile`、格式畸形、名称重复或超出词表范围，`description` 或 `input_schema` 结构错误，`environment` 不是对象，或 `documents` 条目不符合规格；错误消息会指明 `tools[i].<field>` 或 `documents[i].<field>`，不做任何写入 |
| `422 Unprocessable Content` | `validation_failed` | 完整的 `services` 映射超出 `envelope_bound`，或 `environment` 超出其大小上限 |

## 发布产物捕获 {#publish-a-capture}

### 端点 {#endpoint-2}

```http
POST /agent_api/v1/executor/uploads
Content-Type: multipart/form-data
```

执行器平面通往统一上传摄取管线的入口（与成员平面入口[文件上传](uploads.md)共享同一底层实现）。

### 请求 {#request-2}

`multipart/form-data` 表单，包含唯一文件字段 `upload[file]`。媒体类型由实际字节内容检测决定；入口处受 `upload_bound` 大小限制约束。

### 响应 {#response-2}

成功返回 `201` 及暂存文件描述符。该上传的创建者记录为当前执行器——每条上传记录的创建者严格二选一：要么是成员（`creating_user`），要么是执行器（`creating_executor`）——执行器平面本身不提供读回文件字节的接口。产物捕获通过在已提交结果的 `content` 中以 `resource_link` 块引用来完成绑定（见[提交结果](executor-inbox.md#commit-a-result)）；未被任何结果引用的孤儿上传会在 1 天后回收清理。其字节内容在成员平面上通过 `GET /agent_api/v1/uploads/{public_id}/bytes` 提供读取，遵循统一的上传访问规则：仅创建者，或能够读取引用了该上传记录的业务行的主体有权访问。

### 状态码 {#status-codes-2}

| 状态码 | 错误码 | 说明 |
| --- | --- | --- |
| `201 Created` | — | 返回已暂存产物捕获的描述符 |
| `400 Bad Request` | `parameter_missing` `parameter_invalid` | 缺少 `upload[file]` 字段，或该字段不是文件 |
| `413 Content Too Large` | `content_too_large` | 超出 `upload_bound` 上限；未暂存任何内容 |
| `401 Unauthorized` | `unauthorized` | 使用了成员 Bearer 凭据，或传输凭据不可用 |

## 执行器上下文 {#executor-context}

收件箱列表、认领、续期以及精确任务读取所返回的可执行工具行均包含可选的 `executor_context`——这是一个独立于 `tool_input` 的不透明 JSON 对象。若编排时显式指定了单数形式的 `executor_context`，则优先采用该值；否则，Nexus 会按首个命中的适用执行地址从已捕获的 `executor_contexts` 映射表中挑选对应值：

| 任务状态 | 映射查找键 |
| --- | --- |
| 已认领（Claimed） | 记录在案的认领方执行器 UUID |
| 未认领但具有已受理 Runner 目标 | 目标 Runner UUID |
| 直接派发给应用地址或工作区覆盖提供方 | 记录在案的收件执行器 UUID |
| 执行器收件箱中未认领的提供方池任务行 | 当前通过鉴权的查看方执行器 UUID |

未认领池任务在成员侧详情中会省略该上下文字段，因为尚无任何执行器认领它。审批通知不会确立执行地址；在审批通过前，唯有已受理的明确 Runner 目标能够匹配映射表中的值。被拒绝或过期的审批绝不会将审批通知接收方变成执行器。

若执行地址尚未确定，或已捕获映射表中不存在该地址对应的键，则会直接省略 `executor_context` 字段。Nexus 绝不会回退使用其他地址（包括应用自身地址）的值。显式捕获的空对象仍原样保留为 `{}`。读取操作仅依据任务已记录的目标地址与认领方取值，绝不会重新路由任务或动态解析应用的当前地址。

各实现端在调用工具处理程序与钩子前自行应用其载荷契约。内核在审批、重试与执行器重启全过程中原样保留已捕获的上下文，且不解析其中的路径语义。编排语法详见[已捕获的执行器上下文](run-steps.md#captured-executor-context)。
