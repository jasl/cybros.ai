# 收件箱认领与结果提交

Runner 协议完全运行在执行器平面上，绝不跨入其他权限平面。核心只有四个动作：读取收件箱、认领任务行、提交执行结果，以及监听新任务到达的实时推送。

## 启动自检 {#bootstrap}

```http
GET /agent_api/v1/executor
```

返回当前传输凭据对应的投递地址信息：`public_id`、`kind`（`agent`、`runner` 或 `tool_provider`）、`status`、`display_name` 与 `credential_epoch`。此请求不提交任何变更；响应中也不包含任何执行主体（execution principal），因为执行器地址仅用于接收投递，每条收件箱任务行都会单独冻结其实际代表的 Agent 权限主体。

## 读取收件箱 {#read-the-inbox}

```http
GET /agent_api/v1/executor/inbox?after={cursor}&limit={n}
```

提供当前地址在整个账户所有活跃运行中待处理工作的完整、水平触发（level-triggered）视图。每条记录包含 `kind`（`tool_call`、`ask`、`approval`）、`run_public_id`、`workspace_public_id`、`conversation_public_id`、`task_key`、`tool_name`、`tool_input`、`executor_context`、`tool_call_id`、`deadline_at`、`timeout_ms`、`claimed` 与 `addressed_to`。每次有界分页扫描都应一直拉取到末尾，下一轮扫描再从头开始。

关于负载语义与参数编排方式，请参阅 [executor context 参考说明](../reference/agent-api/executor.md#executor-context)。

## 认领任务 {#claim}

```http
POST /agent_api/v1/executor/inbox/{run_public_id}/{task_key}/claim
```

在目标行级锁保护下原子裁决，确保每一个挂起的调用至多只被一个执行器认领执行。成功获批需同时满足：该行确实投递给当前执行器（或是当前工具提供方所属连接池的任务行）、类型为 `tool_call`、在仍可应答的运行中处于已派发挂起状态，且在当前代数（generation）中尚未被认领过；同时当前执行器对该运行冻结的应答 Agent 仍具备准入资格，且运行创建者对所属工作区仍持有写入权限。

| 拒绝响应 | 含义 |
| --- | --- |
| `409 not_addressed_here` | 投递给了其他执行器，或是无投递地址的内核工具 |
| `409 not_claimable_kind` | 该行是追问（`ask`）或审批（`approval`），不可由执行器认领 |
| `409 task_not_claimable` | 任务已结算完毕，或所属运行已停止 |
| `409 already_claimed` | 当前代数下已被其他工作协程/进程认领 |
| `409 not_eligible`、`409 not_authorized` | 执行器失去准入资格，或运行创建者失去工作区写入权限 |

认领成功后返回 `{ task, claim: { claim_token, deadline_at } }`，即完整可执行任务行与认领令牌。**每次认领都会轮换生成全新的 `claim_token`**，因此假死后恢复的旧 Runner 进程绝不可能覆盖当前实际持有者的结果。认领一直有效至该挂起任务自身的截止时间——全局只有一个时钟，没有租约（lease），也没有心跳（heartbeat）——而认领动作本身会重新启动这段倒计时。

## 延长截止时间与上报进度 {#extend-and-progress}

```http
POST /agent_api/v1/executor/inbox/{run_public_id}/{task_key}/extend
POST /agent_api/v1/executor/progress
```

当截止时间临近但任务仍在执行时，当前认领者可以发送 `{ claim_token, timeout_ms }` 延长截止时间：这只是在受限范围内推迟同一个任务时钟，并写入一条 `task_deadline_extended` 事件记录，绝不会引入第二个计时器。等待子任务或等待人工响应期间同样沿用这套认领与续期契约。瞬态流式输出与耗时更新通过 `POST /agent_api/v1/executor/progress` 上报（返回 `202`）。被工具提供方接管的内核工具行（例如 `nexus.memory`）还会在收件箱行上附带 `scope` 对象，以便执行器强制校验绑定的根目录边界。

## 读取已有认领 {#read-the-claim}

```http
GET /agent_api/v1/executor/inbox/{run_public_id}/{task_key}/claim
Claim-Token: …
```

用于恢复错过的取消通知。该读取操作校验认领者身份与 `Claim-Token` 并投影当前派发状态，既不会授予新工作，也不会延长截止时间。一旦返回状态显示 `inactive`、`missing` 或 `not_claimant`，执行器应立即取消本地正在运行的原始任务。任务从收件箱列表中消失、执行器暂停接单或会话切换默认 Runner 都不会撤销已经成立的认领。

## 提交结果 {#commit}

```http
POST /agent_api/v1/executor/inbox/{run_public_id}/{task_key}/commit
```

```json
{
  "claim_token": "…",
  "content": "…",
  "structured_content": { "…": "…" },
  "is_error": false,
  "outcome": "completed",
  "title": "read note.txt",
  "metadata": { "…": "…" }
}
```

请求体中只有 `claim_token` 是必填项，`outcome` 默认为 `completed`。**每次提交都包含两个正交维度：**

- `outcome: "completed"` 搭配 `is_error: true` 表示工具**已经成功运行**但返回了业务/命令错误——这部分输出会作为普通数据交给模型阅读，供模型自行修正下一次调用。
- `outcome: "failed"` 表示工具根本无法正常执行（记为 `tool_failed`），此时交由任务自身的失败策略（failure policy）接管处理。

如果把这两者混为一谈，模型就会失去根据报错信息自我修复调用的机会。

结果负载分为三个通道，各司其职：`content` 遵循 MCP `CallToolResult.content` 结构——可以是纯字符串，也可以是由文本块与指向当前执行器捕获产物的 `resource_link` 块组成的数组——它是模型唯一会读取的通道；`structured_content` 可存放任意 JSON 值，原样持久化并在读取任务详情时返回，绝不会渲染给模型；`metadata` 则供执行器存放自有元数据。当当前模型支持对应媒体类型时，绑定的图片与 PDF 捕获产物会作为多模态附件传递给模型。

即使执行器的人类管理者正处于移除停机收敛流程中，已认领的任务依然可以凭有效的 `claim_token` 与当前传输凭据完成结果提交；但迟到的结果无法覆盖已进入强制停止（force-stop）终态的任务。

## 超时结算 {#expiry}

超过截止时间仍未提交结果的认领，会由后台清扫器根据任务冻结的副作用画像（effect profile）统一结算：可安全重放的调用会以 `tool_timeout` 失败并按策略自动重试；不可重放的调用则会进入 `uncertain` 状态——因为外部副作用可能已经发生，系统绝不会盲目重跑——必须等待人工明确下达 `retry`（重试）或 `abandon`（放弃）指令。

## 实时推送 {#push}

`/agent_api/v1/cable` 上的执行器收件箱频道会推送 `work_available`（仅携带运行 ID、任务键与工具名，不含可执行负载），并向当前认领者推送 `work_canceled`，以便任务被停止时本地处理程序能立即联动中止。未使用官方 SDK 而自行订阅 WebSocket 的客户端，在收到服务端 `ping` 帧时必须回复携带 `{"action":"pong"}` 的 Action Cable `message`，以维持在线状态（presence）并保持连接不断开。订阅实时流期间仍应保持周期性 HTTP 轮询作为兜底。

## 任务级子操作 {#child-operations}

任何已被认领的工具都可以在现有认领凭证下通过任务级子操作协议发起子工作——向人类发起追问、调用托管语言运行时、继续派发其他工具调用——观察子工作结果后再提交自身的最终结果。等待期间本地处理程序保持存活并按常规方式续期截止时间。rho 的 `code` 工具以及在工具内部发起 `ask` 追问正是基于这一机制实现的。

每个动作的完整字段表、续期与进度上报接口、生命周期钩子任务以及委托上下文压缩协议详见[执行器收件箱参考文档](../reference/agent-api/executor-inbox.md)；子操作协议详见[任务级子操作参考文档](../reference/agent-api/executor-operations.md)。

## 挂载交互式传输通道 {#attach-an-interactive-transport}

显式支持实时交互的处理程序可以在原始认领下交换有界 WebRTC 会话描述，并实时校验当前的交互授权状态。关于双凭据平面、1 秒授权窗口以及 `rho-env` 中的 `context.realtime` 用法，请参阅[任务实时信令参考文档](../reference/agent-api/task-realtime.md)。在交互暂停（Pause）或短暂网络抖动期间，处理程序继续保有相同的本地资源与执行所有权；何时释放底层资源仍由既有的 Stop 指令与本地进程清理逻辑决定。
