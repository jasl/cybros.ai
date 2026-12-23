---
description: "执行器收件箱协议——读取寻址任务行、排他性认领、读取已绑定附件、延长截止时间、单次结果提交、到期结算、Action Cable 实时推送、进度帧上报、以任务寻址的运维请求、生命周期钩子任务与委托上下文压缩。"
---

# 执行器收件箱（Executor inbox）

执行器协议完全运行在执行器传输平面（executor plane）之上，绝不跨平面混用：凭据直接唯一标识当前执行器地址，且该执行器自己的收件箱即为唯一权限作用域——不按工作区分桶，成员平面 Bearer 凭据也无法访问本页任何一个入口。核心由四个动作构成：读取收件箱、排他认领任务行、提交单次结果，以及监听新任务到达的实时推送。完整协议契约结构固化于 `contracts/nexus/v1/executor_inbox.json`。

执行器地址本身（类型、发现、服务宣告与产物捕获上传）见[执行器宣告（Executor）](executor.md)；在已持有认领下发起子任务与编程式编排见[任务级子操作（Executor operations）](executor-operations.md)。

## 路由 {#routes}

```http
GET  /agent_api/v1/executor/inbox?after={cursor}&limit={n}
POST /agent_api/v1/executor/inbox/{run_public_id}/{task_key}/claim
GET  /agent_api/v1/executor/inbox/{run_public_id}/{task_key}/claim
GET  /agent_api/v1/executor/inbox/{run_public_id}/{task_key}/attachments/{upload_public_id}
GET  /agent_api/v1/executor/inbox/{run_public_id}/{task_key}/attachments/{upload_public_id}/bytes
POST /agent_api/v1/executor/inbox/{run_public_id}/{task_key}/extend
POST /agent_api/v1/executor/inbox/{run_public_id}/{task_key}/commit
POST /agent_api/v1/executor/progress
WS   /agent_api/v1/cable
```

## 读取收件箱 {#read-the-inbox}

### 端点 {#endpoint}

```http
GET /agent_api/v1/executor/inbox?after={cursor}&limit={n}
```

返回当前执行器地址视角下，内核在整个账户所有存活 Run 中寻址给它的全部待办与通知行：采用**电平触发（level-triggered）**且完整无遗漏。收件箱是当前状态视图而非阅后即焚的消息队列：已应答结算的工作会自动离开收件箱；曾经休眠、崩溃、重启或漏掉实时推送的 Runner 只需重新拉取收件箱即可发现所有待处理工作。分页游标为不透明字符串，单页条数有界（默认 `50`，最大 `200`）；无法解析的非法游标返回 `400 parameter_invalid`。

### 响应 {#response}

```json
{
  "tasks": [
    {
      "kind": "tool_call",
      "run_public_id": "01900000-0000-7000-8000-00000000000a",
      "workspace_public_id": "01900000-0000-7000-8000-000000000001",
      "conversation_public_id": "01900000-0000-7000-8000-00000000000c",
      "parent_public_id": null,
      "task_key": "r1t0",
      "tool_name": "read",
      "tool_input": { "path": "note.txt" },
      "tool_call_id": "call_1",
      "started_at": "2026-09-07T10:00:00Z",
      "deadline_at": "2026-09-07T10:00:30Z",
      "timeout_ms": 30000,
      "claimed": false,
      "addressed_to": { "role": "runner", "executor_public_id": "01900000-0000-7000-8000-000000000002" }
    },
    {
      "kind": "ask",
      "run_public_id": "01900000-0000-7000-8000-00000000000a",
      "workspace_public_id": "01900000-0000-7000-8000-000000000001",
      "conversation_public_id": "01900000-0000-7000-8000-00000000000c",
      "parent_public_id": null,
      "task_key": "r2t0-ask-1",
      "prompt": "Migrate users.email to citext now, or in the maintenance window?",
      "options": ["Now", "In the maintenance window"],
      "multi": false,
      "started_at": "2026-09-07T10:00:04Z",
      "deadline_at": "2026-09-08T10:00:04Z",
      "timeout_ms": 86400000,
      "claimed": false,
      "addressed_to": { "role": "agent", "executor_public_id": "01900000-0000-7000-8000-000000000003" }
    },
    {
      "kind": "tool_call",
      "run_public_id": "01900000-0000-7000-8000-00000000000a",
      "workspace_public_id": "01900000-0000-7000-8000-000000000001",
      "conversation_public_id": null,
      "parent_public_id": null,
      "task_key": "r3t0",
      "tool_name": "memory_read",
      "tool_input": { "path": "workspace/notes.md" },
      "scope": {
        "bindings": [
          { "name": "workspace", "scope": "workspace", "access": "read_write", "workspace_public_id": "01900000-0000-7000-8000-000000000001" },
          { "name": "user", "scope": "user", "access": "read_write", "user_public_id": "01900000-0000-7000-8000-000000000003" }
        ]
      },
      "tool_call_id": "call_3",
      "started_at": "2026-09-07T10:00:09Z",
      "deadline_at": "2026-09-07T10:00:39Z",
      "timeout_ms": 30000,
      "claimed": false,
      "addressed_to": { "role": "tool_provider", "executor_public_id": "01900000-0000-7000-8000-000000000030" }
    }
  ],
  "pagination": { "next_after": "…" }
}
```

### 收件箱行类型 {#row-kinds}

| `kind` | 含义 | 如何完结结算 |
| --- | --- | --- |
| `tool_call` | 挂起等待执行的工具调用 | 在执行器平面先 `claim` 认领，再 `commit` 提交结果 |
| `ask` | 模型向人类发起的提问 | 通过成员平面的 `resolution` 入口回答，或等待时钟超时 |
| `approval` | 挂起等待审批人决策的工具调用 | 在成员平面调用 `approve` 或 `deny`，或等待时钟超时 |

`tool_call` 行携带 `tool_name`、`tool_input` 与 `tool_call_id`。

`ask` 行若为[结构化类型提问](run-steps.md#typed-questions)则携带 `fields`（在成员平面 `resolution` 接口通过 `answer` 回答）；否则携带 `prompt` 以及提问附带的 `options`（字符串数组）和 `multi` 布尔位，且不含任何 `tool_*` 字段。`ask` 行**绝不能在执行器平面认领或提交**：在存续期间其 `claimed` 始终为 `false`，对其调用认领或提交接口会返回 `not_claimable_kind`；最长挂起等待 24 小时。仅当所属 Run 拥有声明 Agent 时才会列入该 Agent 收件箱；人类成员直接创建的纯个人独立 Run 中的 `ask` 不寻址给任何执行器。

`approval` 行是在档案 `ask` 或 `rules` 审批模式下挂起等待审批决策的工具调用，会携带 `tool_name`、`tool_input` 以及——所有行类型中唯一携带该字段的——冻结的 `effect_profile`（供审批界面展示风险画像）出现在对应 Agent 的收件箱中。其 `deadline_at` 设为 24 小时后，同样绝不能在执行器平面认领或提交（返回 `409 not_claimable_kind`）。在 `bypass` 模式下不会有任何工具停留在此状态；人类成员自己的纯独立 Run 同样不向任何执行器投递审批通知。

简言之，`ask` 与 `approval` 行只是投递给 Agent 应用的**展示通知**：机器在执行器平面认领并提交工具调用，而人类（或拥有成员权限的主体）在成员平面裁决提问与审批（见 [Runs](runs.md)，以便在审计记录中准确记下做出决定的成员主体）。客户端遇到未来新增的未知 `kind` 时应安全透传忽略，切勿崩溃。

### 收件箱行字段 {#row-fields}

**`tool_alias`** —— 当模型是通过内核工具的自定义别名发起调用时（见[当前成员档案](profile.md)），该字段记录模型实际呼叫的别名拼写，与内核规范传输名 `tool_name` 并列；其余所有行均省略此字段。

**`workspace_public_id`** —— 在每一条收件箱与认领返回的任务行上均必填且非空：标识所属 Run 所在的工作区（涵盖独立运行、子智能体会话、提问与审批）。执行时请以这个内核下发的权威作用域为准；事后修改默认工作区不会影响已在途的工作。该字段仅为常规归属元数据，不会拓宽下方 `scope` 的授权范围。

**`conversation_public_id`** —— 所属 Run 关联的会话 UUID；独立 Run 时显式为 `null`。Runner 上由工具启动的后台进程生命周期跟随该会话：Runner 按会话追踪其启动的子进程，并在会话事件流播报 `conversation_ended` 时终止清理相关进程（见[会话](conversations.md)）。

**`parent_public_id`** —— 子智能体会话的父会话公开 UUID；根会话或独立 Run 为 `null`。即使父会话日后被物理回收，该字段依然保留。

**`addressed_to`** —— 任务派发启动时内核锁定的目标执行器地址，对于工具提供方共享池任务则仅标明角色（`{ "role": "tool_provider" }`），在派发时写入。`target` 字段另行暴露任务受理时刻选定的具体 Runner；事后更改默认 Runner 不会改变这两个字段中的任何一个。

**`scope`** —— 随派发给外部工具提供方的内核同名覆盖工具一并下发。对于被外部覆盖的记忆工具，其结构为 `{ "bindings": [ … ] }`：每个条目包含 `name`、`scope`、`access` 以及对应的 `conversation_public_id`、`workspace_public_id`、`user_public_id` 或 `agent_public_id`（即当前回答者 Agent 自身的 ID）。记忆路径的第一段匹配 `name`，外部提供方必须严格按该条目的 `scope` 与公开 UUID 隔离存储主键，绝不能自行猜测默认集合。该绑定集合取自本次执行冻结的配置（已不可用的数据源自动剔除）：空数组不授予任何根路径；只读绑定严禁写入修改文档（内核会在派发前直接拦截缺失根路径与只读绑定上的修改调用）；不带路径前缀的列表与正则搜索仅检索下发的绑定范围；`tool_input` 原样透传。对于按来源路由的 `skill` 加载任务行，`scope` 保留 `{ workspace_public_id, conversation_public_id | null, user_public_id }`。其余普通工具行不含 `scope` 字段。

**`timeout_ms`** —— 每一行挂起等待的时长预算基准（毫秒），`deadline_at` 正是基于它计算得出：工具调用行依次取步骤显式编写的 `timeout_ms`、执行器宣告工具时声明的 `timeout_ms` 或内核默认值；`ask` 或 `wait` 取各自设定值并封顶 24 小时；`approval` 审批行固定为 24 小时。该字段值永不改变——认领操作会基于它重置 `deadline_at`，延期操作会推进 `deadline_at`——因此执行器无需读取校准系统时钟即可直接获知自己获批的预算时长。

**`claimed`** —— 标记该任务行在**当前这一代（generation）**是否曾被任何执行器认领过。已经被认领过的同一代任务绝不会二次授予给任何人，因此从崩溃中重启恢复的 Runner 看到自己曾认领过的行处于 `claimed: true` 时，只需静待其自身截止时钟到期结算即可。

正在本地执行任务的认领者应通过下方的“读取现有认领状态”接口来发现可能漏收的取消通知；切勿仅凭某一行从收件箱列表中消失就自行推断任务被取消。

## 认领任务 {#claim}

### 端点 {#endpoint-1}

```http
POST /agent_api/v1/executor/inbox/{run_public_id}/{task_key}/claim
```

任何一个挂起的工具调用最多只能由唯一一个执行器实例执行；这一排他归属正是在此端点通过任务行级锁原子拍板决定的。认领本身即返回完整执行载荷：最理想的低延迟路径是“收到实时推送 → 直接调 `claim` → 本地运行 → 调 `commit` 提交”，全程无需先拉取收件箱列表；而收件箱列表始终作为最终事实真相与断线恢复通道兜底。

### 授予条件 {#grant-conditions}

| 准入条件 | 不满足时的拒绝响应 |
| --- | --- |
| 该行明确寻址给当前执行器，或是当前 `tool_provider` 已宣告服务该工具名的池化行 | `409 not_addressed_here` —— 内核内置工具无外部寻址方，而寻址给同账户下另一台执行器的行返回此冲突码而非伪装成不存在 |
| 该行类型为 `tool_call` | 对 `ask` 或 `approval` 行调用返回 `409 not_claimable_kind` |
| 该行当前处于仍可应答 Run 上的 `dispatched` 派发挂起态 | 任务已结算或所属 Run 已停止时返回 `409 task_not_claimable` |
| 该行在当前这一代从未被认领过 | `409 already_claimed` —— 已超时的旧代认领绝不二次重授，由后台扫描按其冻结的 `effect_profile` 统一结算 |
| 当前执行器对该 Run 冻结的回答主体依然具备服务资格 | `409 not_eligible` |
| 该 Run 的创建者在所属工作区上依然保有写权限 | `409 not_authorized` |

后续提交结果（`commit`）时同样保留对 Run 创建者工作区写权限的校验；但已成功认领任务的执行器在其人类管理者进入关停流程期间仍被允许如实提交在途结果（见下文）。

同一个应用地址可以同时为其主 Agent 以及归属同一活跃人类负责人名下的命名 Agent（named Agents）提供服务。此时命名 Agent 依然是独立的执行主体（execution principal）；共用传输地址不会共享额外的工具、记忆或成员权限。一旦命名 Agent 被移除或转移给其他负责人，系统会立即关闭其新任务认领与任务级子操作准入，而不会吊销宿主应用自身的传输凭据。

### 响应 {#response-1}

```json
{
  "task": { "…": "…" },
  "claim": { "claim_token": "…", "deadline_at": "2026-09-07T10:00:30Z", "remaining_ms": 30000 }
}
```

`task` 即收件箱列出的同一可执行任务行结构，完整包含 `workspace_public_id`、`tool_input` 与 `tool_call_id`；`claim.remaining_ms` 返回由服务端时钟测算的当前剩余毫秒数，使存在时钟偏差的内网执行器可直接锚定本机单调时钟计算本地截止时间。

每次认领都会签发一个全新的随机轮换 `claim_token`，防止假死复苏的旧实例误将后来重试产生的新一代工作覆盖结算。认领在挂起自身的 `deadline_at` 到期前持续有效——单一时钟机制，没有独立租约表，也没有高频心跳包——且成功认领瞬间会将该时钟按完整预算重新起算，确保认领者拿到足额的执行时间，而非扣除排队等待耗时后的残余时间。排他性严格认令牌（token）不认地址：即便来自同一个执行器地址的并发认领请求也会彼此竞争，第二次重复认领同样会被一视同仁地拒绝（复制同一份传输凭据并不会产生多个独立身份）。在工具内部等待子任务或等待人工输入期间，依然沿用同一份认领与延期续期契约：观测等待窗口结束并不会自动完结父工具调用，本地资源占用上限仍由执行器运行时自行管理。

## 读取已绑定附件 {#read-bound-attachments}

### 端点 {#endpoints}

```http
GET /agent_api/v1/executor/inbox/{run_public_id}/{task_key}/attachments/{upload_public_id}
GET /agent_api/v1/executor/inbox/{run_public_id}/{task_key}/attachments/{upload_public_id}/bytes
Claim-Token: <the token granted to this execution>
```

### 响应 {#response-2}

元数据接口返回标准描述符 `{ "upload": { public_id, filename, content_type, byte_size, created_at } }`。字节流接口直接流式传输原始文件字节，原生支持 HTTP `Range` 分段读取（`206`），且绝不重定向到外部对象存储签名 URL。两个接口响应头均固定携带 `Cache-Control: no-store`；认领凭证仅通过请求头 `Claim-Token` 传递，绝不会在响应中回显。

### 规则 {#rules}

请求方执行器与 `Claim-Token` 必须精确匹配当前仍处于 `dispatched` 派发态且尚未过期的有效认领：执行器或令牌不匹配返回 `409 not_claimant`；认领已过期或任务已结算返回 `409 claim_inactive`；缺少凭证请求头返回 `400 parameter_missing`。Run 与任务均限定在当前执行器所属账户内；文件不存在、无实体字节或未绑定到当前可达范围时一律返回 `404 not_found`（不泄露描述符）。

目标文件必须通过上传关联表绑定在以下任一合法范围内：当前 Run 的某个输入或结果节点、当前 Run 对应精确会话候选回答的提示词（prompt），或当前会话提示词组装表面可达的前序激活候选回答（涵盖前序轮次的提问附件、正文附件及其底层 Run 产出的结果捕获文件）。该历史可达范围严格遵守分支（fork）分界线与 `concealed` 隐藏抹除边界，排除未来轮次与非激活旧候选，且在上下文压缩摘要保留了附件引用指针时跨越压缩截断点依然可读；因目标模型不支持原生多模态而在提示词中降级为索引行并不会撤销该附件的绑定读取权限。同一账户下其他未绑定的暂存上传文件或无关 Run 的捕获产物均无权读取。反之，执行器在提交工具结果时引用发布捕获产物，仍必须是当前提交执行器自己上传的捕获（或当次受控子操作保留的捕获）。

由于附件读取权限直接附着在已持有的有效认领之上，中途暂停 Run 或修改会话默认 Runner 既不需要重新派发新任务，也不需要借用成员平面凭据。读取过程不加业务写锁，既不自动续期截止时间，也不结算任务；适用常规鉴权与速率限制，每次流式传输开始前均实时复核认领有效性（中途吊销不会追回已发出的字节）。Runner 的 `file_import` 能力正是基于这两个接口在本地构建可随时重建的临时工作副本，而持久化的权威附件所有权始终留在 Nexus。

## 读取现有认领状态 {#read-an-existing-claim}

### 端点 {#endpoint-2}

```http
GET /agent_api/v1/executor/inbox/{run_public_id}/{task_key}/claim
Claim-Token: <the token granted to this execution>
```

对所有类型的执行器开放。认领凭证必须放在 `Claim-Token` 请求头中，绝不接受查询参数或请求体传参。

### 响应 {#response-3}

```json
{ "claim": { "active": true } }
```

Nexus 首先核对任务行的当前认领执行器与原始 `Claim-Token`，随后报告该任务是否仍处于 `dispatched` 派发运行态。该只读检查既不会续期认领，也不会改动 `deadline_at`；全程不加业务锁、不写任何状态、也不触发任务调度。响应固定带 `Cache-Control: no-store`，且绝不回显令牌或可执行输入载荷。

| 服务端观测状态 | 响应结果与客户端动作 |
| --- | --- |
| 认领执行器与令牌完全匹配，且任务仍处于 `dispatched` | `200`，`active: true`。Run 暂停（paused）、挂起待处理（needs_attention）或优雅取消等待期均不会使正在运行的认领失效。 |
| 认领执行器与令牌完全匹配，但任务已结算终态化 | `200`，`active: false`。请立即终止本次本地执行（用于兜底恢复漏收的强制停止或取消推送）。 |
| 认领者不同、令牌不匹配，或同一 `task_key` 重试换代后持旧令牌来查 | `409 not_claimant`。请立即终止旧的本地执行。 |
| 任务不存在、所属 Run 不存在或已标记墓碑，或不属于当前账户 | `404 not_found`。所绑定的认领已不复存在。 |
| 缺失或空白的 `Claim-Token` 请求头 | `400 parameter_missing`（指明缺失的请求头名称，绝不回显令牌值）。 |

这项状态核验不依赖当前收件箱列表可见性、工具宣告状态、会话当前默认 Runner 或新工作准入资格：已认领的任务在默认 Runner 切换或其人类管理者进入关停流程期间依然保持有效，直至其自身生命周期正常完结。该读取反映数据库持久化状态，不会在读取时提前推演超时结算——超时裁定仍由后台扫描与提交入口权威执行。

即使 Action Cable 实时连接保持畅通，只要本地任务仍在运行，执行器就应当定期轮询此接口。遇到网络错误、`429` 限流、响应格式异常或传输抖动时，**绝不能将其误判为任务已取消**：应保留本地执行上下文、资源与原定截止时间，遵守 `Retry-After` 退避，并让终态凭据失效逻辑仅在明确的鉴权权威信号下触发。查询请求报错本身不会释放本地并发工作池配额——本地配额只能在实际执行协程/线程让出或退出时归还。触发本地取消时必须精准作用于持有该旧令牌的那一次具体执行上下文，切勿误杀后来在同一 `task_key` 下新认领的新一代执行。参考 Runner 实现默认每 5 秒检查一次（大规模并发池可适当拉长间隔）。在途控制请求的本地截止时间处理遵循下方[到期结算](#expiry)中的尽力而为规则。

认领状态 `GET` 查询拥有独立的每分钟 `600` 次调用者速率配额（而认领 `POST` 接口使用常规的每分钟 `6,000` 次配额）；两者均受源 IP 兜底限流保护，触发 `429` 时返回整数秒级的 `Retry-After`。

## 延长截止时间 {#extend}

### 端点 {#endpoint-3}

```http
POST /agent_api/v1/executor/inbox/{run_public_id}/{task_key}/extend
```

### 请求 {#request}

```json
{ "claim_token": "…", "timeout_ms": 300000 }
```

只有该行当前的合法认领者才有权延期——必须同时匹配认领该行的执行器地址与当次认领签发的 `claim_token`（其他任何地址或旧执行遗留令牌一律返回 `409 not_claimant`）——且目标行必须是存活且未被切断执行源的 Run 上处于已认领 `dispatched` 状态的挂起任务（未认领、已结算、尚在排队、`ask` 提问行或已停止的执行一律返回 `409 not_extendable`）。即使后台超时扫描尚未扫到该行，只要当前时刻已经达到或超过现有的 `deadline_at`，延期请求同样会返回 `409 not_extendable`，且不修改任务状态、不拨动时钟、不播报任何事件。Run 处于暂停（paused）或待修复挂起（hold）期间依然允许合法认领者正常续期。

`timeout_ms` 表示**从当前时刻重新起算**的新预算时长：新的 `deadline_at` 设为 `now + timeout_ms`，上限同时受该工具宣告的 `timeout_ms`（若宣告了）与内核全局单次上限 1 小时（`3,600,000` ms）双重约束（超限返回 `409 extension_too_long`）；非正整数值返回 `422 invalid_timeout_ms`。续期次数不设上限，也不设整次 Run 的总墙钟硬上限：只要认领者存活且持续续期即可一直运行下去，期间仍随时响应单任务取消或整次 Run 强制停止；一旦认领者停止续期，当前生效的 `deadline_at` 即为最终裁决期限。

### 响应 {#response-4}

返回与认领成功完全一致的 `{ task, claim: { claim_token, deadline_at, remaining_ms } }` 结构，其中 `deadline_at` 与 `remaining_ms` 更新为新截止时间，`claim_token` **保持不变不轮换**。该写入直接拨动该认领名下唯一的那块时钟，使后台超时扫描水位随之推后；任务行上的基准字段 `timeout_ms` 保持原值不变（预算定额不动，仅推进底层截止时钟）。每次延期都会在宿主事件流上播报一条 `task_deadline_extended { task_key, deadline_at, by, timeout_ms }`（`by` 为认领者的公开 UUID）。

在 Run 暂停（paused）期间，数据库持久化存储的截止时间基于冻结的 Run 时钟计算，而接口返回的 `task.deadline_at` 与 `claim.deadline_at` 会将剩余窗口映射为当前真实墙钟时间，以便存活执行器无需改动本地定时器与续期循环；待 Run 恢复运行（resume）时，系统会将存储时钟一次性向后顺延整个暂停持续时长。对于认领者未及时续期而已经过期的截止时间，迟到的结果提交依然按超时处理：延期只能事前预防过期，绝不能事后绕过过期。

## 提交执行结果 {#commit-a-result}

### 端点 {#endpoint-4}

```http
POST /agent_api/v1/executor/inbox/{run_public_id}/{task_key}/commit
```

### 请求 {#request-1}

```json
{
  "claim_token": "…",
  "content": "…",
  "structured_content": { "…": "…" },
  "result_type": "complete",
  "is_error": false,
  "outcome": "completed",
  "title": "read note.txt",
  "metadata": { "…": "…" }
}
```

仅 `claim_token` 为必填项；`outcome` 默认为 `completed`。此入口仅用于结算工具调用：对 `ask` 或 `approval` 行调用会像认领入口一样返回 `409 not_claimable_kind`（它们只能在成员平面裁决）。

**两个正交结果维度。** `outcome: "completed"` 搭配 `is_error: true` 表示“工具已成功运行，但工具自身业务逻辑返回了错误”：该错误文本会作为业务数据交给下一轮模型继续阅读处理，并带错误标记以防模型将其误读为正常成功输出。而 `outcome: "failed"` 则表示“工具根本无法运行完成”（记录为 `tool_failed`），直接触发该任务自身的 `on_failure` 失败策略。

**三个输出通道，职责严格单一。**

| 字段 | 职责与语义 |
| --- | --- |
| `content` | 对应 MCP 的 `CallToolResult.content`：既可以是纯字符串，也可以是由两类分片组成的数组——`{ "type": "text", "text" }` 与 `{ "type": "resource_link", "uri": "nexus://uploads/<public_id>", "name", "mimeType"?, "size"?, "title"?, "description"? }`（对应 MCP 的 `ResourceLink`，其中 `name` 必填）。`uri` 必须指向当前提交执行器自己上传的捕获产物（见[发布捕获产物](executor.md#publish-a-capture)），或当前任务已封存子操作观测所保留的捕获产物，否则返回 `422 unknown_result_upload` 且保持挂起状态不变；使用其他任何 URI scheme 返回 `invalid_content`。**这是模型唯一能够读到的通道**：文本块按原文字呈现，非媒体文件链接按标准 MCP `resource_link` JSON 按序呈现；指向已绑定图片与 PDF 上传文件的链接（按上传文件实际检测到的媒体类型判定，而非链接填写的 `mimeType`）在当前模型原生支持该媒体模态时，会合并为紧跟在本轮最后一个工具结果之后的附件消息直接传给模型，不支持时则渲染为标准索引说明行。后续轮次会随该模型轮次保留这些结果附件（同样受模型选择、历史预算、剪枝与压缩规则管辖）。纯结构化结果可将文本留空。 |
| `structured_content` | 对应 MCP 的 `structuredContent`：任意合法 JSON 值（包含显式 `null` 与 `false`；省略该字段表示未设置，显式传 `null` 则作为存储值落库）。完整存储并在任务详情读取接口原样返回，**绝不渲染给模型阅读**；若 Runner 希望模型看到结构化数据，请将其序列化写入 `content`。由内核创建的生命周期钩子任务会额外按下方[生命周期钩子任务](#lifecycle-hook-tasks)的规则解析此处的控制决策对象；普通工具即便输出了同名键也完全视为不透明业务数据。 |
| `metadata` | 对模型完全不可见的执行元数据载体：受 `envelope_bound` 大小限制的 JSON 对象，随任务详情接口返回，其中保留唯一一个系统约定键 `checkpoint`。 |

`title` 是供前端界面在折叠状态下展示的单行摘要标题，遵循 [Runs](runs.md) 的长度与格式规范。

### 检查点（Checkpoints） {#checkpoints}

`metadata.checkpoint` 存放宣告该能力的 Runner 在执行本次写工具前为本地工作环境拍摄的状态记录，支持任意 JSON 对象并由内核原样存储与返回。`rho-env` 在此写入 `{ hash, store }`（Runner 本地 SQLite 存储中的不透明清单哈希与存储库 ID；当操作目标位于工作根目录之外时附带 `outside: [paths]`，命中 `.gitignore` 时附带 `ignored: [paths]`），或在放弃捕获时写入 `{ skipped, bytes, files }`。内核仅读取其中是否存在 `hash` 以生成副作用投影，不解释其余任何内部字段；任务行的认领者（`claimed_by_executor_public_id`）即为写入该检查点的 Runner。

支持检查点的 Runner 还会同时宣告两个不带模型描述与参数 schema（从而对模型隐藏、绝不进入模型工具声明）的受控工具：写类型的 `checkpoint_restore`（接收 `{ checkpoint, store? }`）与只读类型的 `checkpoints`（接收 `{}`、`{ run }`、`{ from, to }` 或 `{ checkpoint }`，均支持可选 `store`）；成员平面客户端通过创建单步骤独立请求 Run 来调用它们。`store` 标识符用于精确定位原始工作根目录，传入未知 `store` 会直接报错拒绝而绝不回退误改当前默认目录；省略 `store` 时，恢复与差异比对作用于当前根目录，而记录列表查询支持跨存储库按 `run` 检索。执行 `checkpoint_restore` 前会先为当前状态提交一份全新的可撤销快照，且一旦发现待覆盖路径中存在当初未被捕获的文件（如被忽略文件或超大文件）便会在改动任何磁盘文件前直接拒绝。中途被取消的恢复可能处于部分应用状态，其前置撤销快照仍可通过 `checkpoints` 查出。后台保留期清理会自动移除过期记录与无引用内容块。检查点存储与 Git 仓库格式完全独立，不做 Git 对象导入或回退。

### 结算规则 {#settlement}

对于普通工具调用，结果提交是严格单次写入（write-once）的，成功时返回结算后的 `{ task }`。结算完成后使用**同一个 `claim_token`** 再次重复提交会幂等返回 `200` 且任务状态保持不变（`idle`）：确保网络丢包重试绝不会变成二次作答。传入错误的、已被轮换取代的或已失效的令牌返回 `409 stale_claim`；任务尚未进入派发运行态返回 `409 task_not_running`。

截止期限拥有最高裁决权：如果在挂起截止时间到期或之后才收到提交请求，系统会直接按到期规则结算该任务——未产生不可重放副作用的记为 `timed_out`，已认领的非可重放调用记为 `uncertain`——并丢弃本次迟到提交的内容。系统会**先校验执行器地址归属，再校验认领令牌**：凡来自未被该行点名的执行器，或在工具池行上来自非实际认领者的提交，无论携带什么令牌一律直接返回 `409 not_addressed_here`。

普通载荷校验失败不会关闭挂起，允许执行器修正后在截止期前重新提交：涵盖 `422 invalid_outcome`、`result_too_large`（`1 MB`）、`invalid_result_type`、`invalid_title`、`invalid_metadata`、`metadata_too_large`、内容语法类的 `invalid_content`、`unsupported_content_kind`、`too_many_content_blocks`，以及 `unknown_result_upload`（全有或全无原子校验；仅仅猜中上传 UUID 不授予任何引用权限）。**唯独一项拒绝例外**：`422 result_unstorable`——表示结果字节永远无法存入数据库（例如包含 NUL 空字节或非法 UTF-8 序列）——此时系统在拒绝该报文的同时会**直接关闭挂起**，将任务定稿为 `failed` 并写入 `error.key: result_unstorable`（具体校验说明记入 `error.detail`）。类型校验拒绝是确定性的，Runner 应在提交前自行清洗输出字节；而因网络断连或 `429` 限流导致的传输层失败，在截止时间之内均可使用同一令牌安全重试。

当执行器的控制人类管理者正处于移除关停流程中时，此前已成功认领的在途任务依然允许正常提交结果：当前绑定的传输连接加上任务自身的有效 `claim_token` 足以证明结果归属，新工作准入资格检查不会拦截在途收尾提交（此时新认领已关闭，未认领的 `ask` 仍需实时资格）。显式吊销执行器凭据与校验 Run 创建者工作区写权限依然照常生效。注意：直接移除 Agent 会立即推进其应用凭据纪元（epoch），使旧传输凭据当场失效，因此被移除的 Agent 无法借用此平滑收尾规则绕过权限围栏；任何晚到结果也绝不能覆盖强制停止（force-stop）已落定的终态。

对于发起过任务级子操作（executor operations）的工具任务，提交最终结果前还要求其名下所有附属子工作均已定稿且已被观测封存或显式释放：最终认领者使用完全相同的内容重试提交，即便已过原认领截止时间仍会幂等返回已存储的结果；若重试内容不一致则返回 `final_result_conflict`；旧代令牌一律返回 `stale_claim`。详见[提交最终结果](executor-operations.md#commit-the-final-result)。

### 回答提问（Ask） {#answering-an-ask}

模型提问在成员平面作答：由具备写权限的成员调用 `POST …/runs/{run_public_id}/tasks/{task_key}/resolution`（见 [Runs](runs.md)），模型自己发起的提问无需解决令牌。传入的 `content` 会在下一轮模型调用中封装为 `<answer task="…">` 呈现给模型；传入 `outcome: "failed"` 则按该提问自身的失败策略向上升级（内核发起的提问失败会直接挂起暂停）。结算记录会准确记下作答成员身份；重复提交回答会幂等返回 `200` 及任务当前状态。

## 到期结算 {#expiry}

后台超时扫描与在截止时间到期后才到达的提交请求，统一遵循同一套到期结算规则：

| 认领状态 | 到期结算结果 |
| --- | --- |
| 从未被认领（Never claimed） | 结算为 `timed_out`（`error.key: tool_timeout`）：无论工具风险画像如何，没有任何代码真正启动过 |
| 已被认领，且工具具备可重放画像（`read_only` 或 `pure` 类型，或幂等性声明为 `intrinsic`） | 结算为 `timed_out`：重复执行一次无害，因此模型可从错误信封中感知超时并自行重发调用，人类成员也可直接点击 `retry` 重试 |
| 已被认领，其他任何风险画像 | 结算为 `uncertain`（`error.key: tool_uncertain`，`error.detail` 明确提示外部副作用可能已经发生）：系统绝不盲目自动重跑。Run 将其作为失败处理——按策略或装入模型错误信封交由模型判断，或将 Run 挂起等待人工确认 `retry`（在保留原定 Runner 目标下开启新一代执行）或 `abandon` 放弃 |

工具到期后绝不会把自己重新放回待认领队列。其名下已受理的子操作与观测记录保持持久化；父工具到期会结算父任务并联动取消附属子工作，每个子任务各自保有其截止时间与副作用记录。任何续期或子操作日志都不会替执行器重建已丢失的进程内存句柄、JS 虚拟机实例或外部连接。

Runner 根据当前认领的 `deadline_at` 预留出结果提交缓冲时间来设定本地处理器截止时刻：一旦到达本地截止时刻，Runner 会向本地处理器发出取消信号，并尽力尝试提交一次 `outcome: "completed"`、`is_error: true` 且正文为以下稳定英文说明的结果："The tool timed out: its granted execution deadline passed before it returned a result. Cancellation was requested; external effects may be incomplete. Check its effect before calling it again." 进程类工具自行负责清理其拉起的子进程；通用截止路径并不承诺所有自定义处理器或外部进程一定立即退出，也不承诺回滚外部副作用。忽略取消信号的处理器会一直持有其本地上下文与并发配额直至实际退出，其事后产生的晚到结果无法覆盖已定稿状态。当本地恰有控制面 HTTP 请求或凭据刷新在途时，本地截止处理采取尽力而为（best effort）原则：在途 HTTP 请求必须设有有穷超时（允许长于任务剩余时间），待该请求返回或超时后再继续执行本地取消与截止流程，且绝不顺延任务截止时间——无需为了强行对齐 HTTP 超时与任务预算而额外引入全局探测超时器或独立并发池。

如果 Runner 崩溃掉线或网络中断，内核可能在存活 Runner 走完上述本地超时上报前就已经先行将该未应答认领结算完毕（此时由冻结的 `effect_profile` 决定记为 `timed_out` 还是 `uncertain`）。本身不设固定执行时长上限的工具（例如外部工具提供方的长耗时工具或委托上下文压缩）正是延长截止时间（`extend`）的典型用武之地：参考 Runner 会在挂起预算过半时自动发起续期，并在运行期间每过半程持续续期；而自带严格超时限制的工具（如 `bash`）则从不自动续期。

## 实时推送（Push） {#push}

使用执行器传输平面凭据作为 Bearer 连接 `/agent_api/v1/cable` 并无参订阅 `AgentAPI::V1::ExecutorInboxChannel`（成员平面凭据不含执行器身份，会被直接拒绝）。频道仅下发三种轻量通知帧，不包含任何可执行输入载荷：

| 帧类型 | 载荷结构 | 含义 |
| --- | --- | --- |
| `work_available` | `{ type, kind, role, run_public_id, task_key, tool_name? }` | 有任务行寻址到了当前执行器：只告知“哪一个任务在哪儿”，绝不下发具体参数。`role` 标明命中的是该地址上的哪个服务角色；Runner 可据此直接按任务路径发起 `claim` 而无需翻页扫描收件箱；并发扇出时逐个向对应执行器发送帧；工具提供方共享池任务会广播给池内每个成员的频道，先成功 `claim` 者得。提问通知帧格式为 `{ type: "work_available", kind: "ask", role: "agent", run_public_id, task_key }`，仅用于提醒 Agent 应用“模型正在等待人工回答”，不可认领。 |
| `work_canceled` | `{ type, run_public_id, task_key }` | 当内核取消某个已被认领的任务行（如会话停止或分支取消）时精准推给当前认领者：通知 Runner 立即终止本地处理器，此后若再提交结果会幂等返回 `idle`。 |
| `operation_ready` | `{ type, run_public_id, task_key }` | 当已认领工具任务名下的扩展子任务结算完成时推给当前认领者：通知正在等待 `POST …/observation` 的编排器立即唤醒拉取结果，避免高频轮询。 |

一旦传输凭据失效（例如重新配对轮换纪元、显式吊销或授权血统失效），WebSocket 连接会在连接权限复核周期内自动关闭（流名称本身不编码纪元号）。HTTP 接口始终是唯一权威事实源：收件箱轮询负责兜底发现新工作，认领状态查询接口负责为正在运行的任务兜底发现漏收的取消信号——任何漏帧都通过对应的权威 HTTP 读取检测恢复，绝不靠“收件箱列表里看不到了”来猜测推断。

## 进度上报 {#progress}

### 端点 {#endpoint-5}

```http
POST /agent_api/v1/executor/progress
```

### 请求 {#request-2}

传入 `{ frame }`，由源认领凭证提供权限围栏校验。

| 进度帧种类 | 结构要求 |
| --- | --- |
| 工具执行进度（Tool progress） | `{ run_public_id, task_key, claim_token, text_tail?, structured? }`；必须由当前有效认领者上报，任务一旦定稿结算即自动丢弃后续帧 |
| 后台进程输出（Process progress） | `{ conversation_public_id \| run_public_id, process_id, source: { run_public_id, task_key, claim_token }, lines[], exit? }`；嵌套的 `source` 标识最初拉起该后台进程的工具任务，其目标执行器、认领者、认领令牌与所属宿主必须全部匹配 |

对于后台长驻进程，启动它的那次原始任务认领在原任务结算完成后依然可继续充当上报凭证；此后会话修改默认 Runner 既不会吊销该上报权，也不会把上报权转授给新 Runner。若原任务发生重试（retry）轮换了认领令牌，或执行明细到期被回收清理，过期的进程进度帧会被拒绝（但不会反过来杀死本地进程，显式指定目标 Runner 的 `read_process` 工具调用依然可用）。认领令牌全程严格保密，绝不会广播到下游事件流中。

### 响应 {#response-5}

所有格式合法的进度帧均返回 `202`。内核自动打上 `type`、`executor_public_id`、毫秒级时间戳 `at`，并在工具认领帧内补上 `tool_name`：`executor_progress` 帧携带 `text_tail` / `structured`，`process_output` 帧携带 `lines[]` / `exit`。请求体超出 `envelope_bound` 返回 `422 frame_too_large`；既不匹配工具任务也不匹配后台进程，或字段类型错误返回 `422 invalid_frame`。每个内核进程对同一业务键按最小时间间隔（`size_bounds` 中的 `progress_min_interval_ms`）做节流保护：上报过快时接口依然返回 `202` 确认，并在服务端静默丢弃超频帧，绝不报错打断执行器。

通过校验的进度帧会以 `{ frame }` 封装（绝不使用 `{ event }`）实时转发到所属宿主的 `progress` 进度流频道上（即宿主事件频道的 `items: "progress"`）。进度帧完全不写入主数据库，也绝不支持历史重放，晚加入的订阅者只看到订阅之后产生的新帧。内核自身在同一条进度流上发出的帧见 [Runs](runs.md)；五种帧类型的完整字典集中列于[会话事件与实时流](conversation-feeds.md)。

## 以任务形式寻址的运维请求 {#requests-addressed-as-tasks}

执行器对外暴露的能力只有两种形态：要么是执行器主动上传发布的捕获产物（capture），要么是作为普通任务寻址给该执行器的工具请求。凡是需要某个特定执行器才能回答的按需请求——例如读取远端工作目录某个文件的字节、拉取某个后台进程的日志——在协议上就是一次彻头彻尾的标准工具调用：由成员平面调用者在任务粒度接口上创建并启动一个仅含单个步骤的独立 Run（见 [Runs](runs.md)：调用 `POST …/runs` 传入 `steps: [{ tool: { name, input, route: { kind: "runner", runner_executor_public_id }, timeout_ms? } }]`、`prompt_mechanism: raw`、`approval_mode: bypass`，随后调用 `POST …/start`），将该工具步骤本身设为交付物。除非 Run 的 `approval_rules` 显式拒绝该工具或针对 `author` 来源配置了 `ask`，否则该步骤按编写者来源直接获批放行。

随后它会作为一条 `conversation_public_id: null` 的普通 `tool_call` 行出现在目标执行器的收件箱中，走上文完全相同的认领、延期与提交接口，按相同的超时扫描规则在截止期限（步骤自定义 `timeout_ms`、工具宣告时长或内核默认值）到期，并由调用者在成员平面的任务详情接口读取结果——包含 `content`（当返回文件捕获时为 `resource_link`）、`title` 与 `metadata`。系统不设第二套旁路控制通道，也不设第二种特殊任务类型：Runner 只需将该运维能力当作普通工具宣告出来（只读操作使用 `read_only` 画像，且刻意省略 `description` 与 `input_schema` 使其绝不会被塞进任何模型工具列表）并按约响应即可；请求未宣告的工具名会在受理时直接拒绝为 `tool_not_served`，派发前撤回宣告同样会以同一错误码使任务失败。派发绝不看实时在线状态（`presence`）：发往离线 Runner 的请求会一直等待直至截止时间耗尽并结算为 `timed_out`。交付物未能成功完成会使该独立 Run 停在 `needs_attention deliverable_unresolved`；Ruby SDK 封装的 `runs.start_tool_call` 与 `wait_for_tool_result` 组合辅助方法会在读取终态任务后自动 `stop` 失败遗留的独立 Run（TypeScript 与 Rust 的工具结果等待器则将该生命周期收尾命令留给上层应用按需调用）。

## 生命周期钩子任务 {#lifecycle-hook-tasks}

档案中声明的[生命周期钩子（lifecycle hooks）](../../build/lifecycle-hooks.md)同样作为标准的 `tool_call` 收件箱行运行。所配置的执行器工具必须按常规方式完成服务宣告，但无需出现在面向模型的 `tool_definitions` 中。认领、审批、延期、超时、取消与结果提交完全复用同一套收件箱协议，不设独立的钩子收件箱。

内核构造的 `tool_input` 固定包含：`event`（`turn_start`、`pre_compact`、`post_compact` 或 `stop`）、触发该钩子的源任务 `task_key`、`run_public_id`、`conversation_public_id`（独立执行时为 `null`），以及 `output_preview` 与 `output_size_bytes`（尚未产出输出时两者均可为 `null`）。轮次内触发的 `pre_compact` 还会额外附带 `compaction_trigger`（`manual`、`usage`、`wall` 或 `overflow`）以及可空的超限幅度 `overshoot_bytes` 与 `overshoot_tokens`（仅当触及 token 上限时才包含 `overshoot_tokens`，且字节估算值并不等同于剪枝操作实际能释放的 token 数）。注意区分两个 key：收件箱行顶层自身的 `task_key` 标识当前需要认领和提交的钩子任务本身，而 `tool_input` 内部的 `task_key` 标识触发该钩子的上游源任务。

普通确认放行提交示例：

```json
{ "claim_token": "…", "content": "Review complete.", "structured_content": { "continue": false } }
```

唯有 `stop` 事件钩子有权请求追加下一轮模型续接执行：

```json
{
  "claim_token": "…",
  "content": "A follow-up is needed.",
  "structured_content": { "continue": true, "feedback": "Run the focused regression check before finishing." }
}
```

钩子决策对象（`structured_content`）必须包含布尔字段 `continue`，且最多只允许额外携带一个可选键 `feedback`：不含 NUL 空字节、最长 `16 KiB` 的字符串，当 `continue: true` 时必填且非空白；其余三种钩子事件必须固定返回 `continue: false`。只有服务端内部打有生命周期钩子标记的任务才会将 `structured_content` 解释为流程控制决策；普通工具调用即便取了相同工具名或返回了完全相同的字段结构，也绝不会产生任何流程控制效力。`stop` 钩子返回的 `feedback` 会成为下一轮模型调用的用户提示词，最大续接轮数受配置声明中 `max_continuations` 的硬上限约束。

决策对象格式不合法会使钩子任务定稿为 `failed` 并标记 `invalid_hook_result`；提交 `is_error: true` 产生 `hook_error`；超出最大续接次数上限产生 `stop_hook_limit`；在没有可继承模型轮次的纯工具 Run 上请求 `continue: true` 产生 `hook_requires_model`。以上均为确定性的任务终态结果，切勿当作网络失败重复重试提交。常规的 `outcome: failed` 与超时到期仍遵循普通工具失败规则。钩子失败会使 Run 挂起等待显式修复：执行 `retry` 会重跑该钩子任务，执行 `abandon` 则放弃该钩子解除挂起继续往下走。对整次 Run 执行强制停止（force-stop）会立即取消挂起的钩子任务，钩子无权否决拦阻强制停止。

## 委托压缩 {#delegated-compaction}

内核自带的摘要器是开箱即用的默认实现。如果某个 Agent 将其 `compaction_policy` 声明为 `{ "mode": "delegate", "tool_name": "…" }`，则每次触发上下文压缩时，系统都会改为向收件箱投递一条 `tool_call` 任务行：工具名为策略指定的 `tool_name`，作为应用自有工具寻址给当前执行主体所属的服务应用地址（Agent 应用地址在此承担应用工具角色，绝非 Runner 目标）。其 `tool_input` 结构按场景分别为：Run 驱动会话轮次内部压缩时为 `{ history, retained_tail, conversation, turn, task }`，独立 Run 压缩时为 `{ history, retained_tail, run_public_id, task }`，会话轮次间压缩时则为 `{ history, retained_tail, conversation, turn }`——其中早期 `history` 已渲染为安全指针格式，`retained_tail` 保留近期完整原文。Agent 像处理任何普通工具行一样认领并提交它：将生成的摘要文本放入 `content` 提交，后续模型轮次即用这段文本替代被压缩的历史；若无法完成摘要则提交 `outcome: "failed"`，随后该模型轮次如实按上下文体积超限失败处理。标记了 `is_error: true` 的 `completed` 提交绝不会被采信为有效摘要。该应用地址必须预先宣告该工具名，否则任务在启动时即直接失败为 `tool_not_served`。

如果委托压缩任务无人应答——例如 Agent 认领后崩溃掉线，或一直未认领直至超时——任务会在截止期限按常规到期规则结算，随后**内核会自动替补追加一次内核自有摘要器**，并播报 `context_compacted { mode: "kernel", trigger: "fallback", fallback_from: <the delegate's key>, fallback_reason: "tool_timeout" | "tool_uncertain" }`（见 [Run 上下文压缩](run-compaction.md)）；若替补摘要再次失败，则如实按体积超限报错。在没有声明 Agent 的纯人类独立 Run 上配置 `delegate` 委托压缩会在步骤追加入口被直接拒绝，返回 `invalid_steps` 及 `delegate_requires_agent`（见 [Runs](runs.md)）。

## 状态码 {#status-codes}

| 状态码 | 错误码 | 说明 |
| --- | --- | --- |
| `200 OK` | — | 成功返回收件箱分页、成功授予认领或读取认领状态、成功延长截止时间，或结果提交已生效 / 幂等忽略（`idle`） |
| `202 Accepted` | — | 格式合法的进度帧已被接收（已广播或因节流静默丢弃） |
| `400 Bad Request` | `parameter_missing` `parameter_invalid` | 缺失或空白的 `Claim-Token` 请求头；收件箱分页游标无法解析 |
| `401 Unauthorized` | `unauthorized` | 凭据缺失、已失效，或不是执行器传输平面凭据 |
| `404 Not Found` | `not_found` | 当前凭据所属账户下不存在该 Run 或任务 key；或请求读取的附件未绑定、不存在或无文件实体 |
| `409 Conflict` | `not_addressed_here` `already_claimed` `task_not_claimable` `not_claimable_kind` `stale_claim` `task_not_running` `not_eligible` | 认领与提交接口的业务冲突拒绝：该行寻址给其他执行器或当前执行器不属于目标工具池（或提交时尝试提交并非自己认领的池化行）；当前代已被认领过；已不再是可认领的挂起状态；行类型为不可认领的 `ask` 或 `approval`；认领令牌已过期失效；任务尚未进入派发运行态；或执行器已失去服务资格 |
| `409 Conflict` | `not_authorized` | 所属 Run 的发起主体已失去所在工作区的写权限（这是关于该行所属 Run 的权限事实，而非当前执行器凭据有误） |
| `409 Conflict` | `claim_inactive` | 附件读取请求指向了已过期或已结算完毕的认领执行 |
| `409 Conflict` | `not_claimant` | 源任务、认领者地址与 `Claim-Token` 三者与当前请求执行器不匹配（适用于附件读取、认领状态查询、延期与进度上报） |
| `409 Conflict` | `not_extendable` `extension_too_long` | 目标行不是仍可应答 Run 上的已认领未过期 `dispatched` 挂起任务，或请求的新预算超出了工具宣告的 `timeout_ms` 或内核 1 小时硬上限 |
| `422 Unprocessable Content` | `invalid_timeout_ms` | 延期接口传入的 `timeout_ms` 不是正整数 |
| `422 Unprocessable Content` | `frame_too_large` `invalid_frame` | 进度帧超出 `envelope_bound` 体积上限；既未关联任务也未关联后台进程，或载荷字段类型不匹配 |
| `422 Unprocessable Content` | `invalid_outcome` `result_too_large` `invalid_result_type` `invalid_title` `invalid_metadata` `metadata_too_large` `invalid_content` `unsupported_content_kind` `too_many_content_blocks` `unknown_result_upload` | 提交结果载荷校验不通过，或 `resource_link` 引用了不属于当前执行器自有的捕获上传；任务继续保持挂起等待修正重交 |
| `422 Unprocessable Content` | `result_unstorable` | 结果字节包含数据库无法存储的非法内容（如 NUL 或非法 UTF-8）；拒绝该报文并直接关闭挂起，任务定稿为 `failed` 且 `error.key: result_unstorable` |
| `429 Too Many Requests` | `rate_limited` | 调用者速率配额或源 IP 兜底配额已耗尽；`Retry-After` 返回整数秒数 |
