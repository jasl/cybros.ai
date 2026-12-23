# 执行器任务级子操作（Executor task operations）

状态：已上线的 Agent API 资源。这是一套与编程语言无关、限定在单个任务作用域内的执行协议。任何 Agent 实现均可通过这些 HTTP 资源使用该协议；语言运行时可将自身操作编译为此协议，而由 Nexus 负责操作受理、依赖调度、观测发布与结果结算。

普通的外部已认领 `ToolTask` 可以受理下属子工作、观测其执行结果，并最终发布自己的顶层结果。在等待期间，其原始认领（claim）始终保持执行所有权；常规的截止时间续期协议负责维持该认领处于活跃状态。任务在受理时捕获的模型与工具上下文决定了它最多能够编排哪些子工作。

路由如下：

```text
GET  /agent_api/v1/executor/inbox/{run_public_id}/{task_key}/operations
POST /agent_api/v1/executor/inbox/{run_public_id}/{task_key}/operations
POST /agent_api/v1/executor/inbox/{run_public_id}/{task_key}/observation
```

这些路由使用常规的执行器传输 Bearer 凭据。该认领仅证明对这一个任务的执行权限；它既不授予成员平面 API 访问权，也不允许任意篡改任务图。提交新子操作要求调用者是当前认领方、认领尚未过期、所属 Run 处于 `running` 状态、源执行仍然有效、执行器具备资格，且 Run 执行主体拥有写入权限。观测操作用于对齐已受理的工作：它同样校验认领身份、活跃执行器、源执行与写入权限，但允许在暂停（Pause）、修复挂起（repair hold）以及优雅停止（graceful Stop）期间继续读取。两类写入均在 Run 锁下与任务派发、超时过期、取消和 Stop 串行化。一旦授予了新一代认领，旧的 `claim_token` 即无法再受理或观测任何工作。

## 读取执行轨迹 {#read-the-execution-trace}

```http
GET .../operations?after=0&limit=100
Claim-Token: <current claim token>
```

`after` 默认为 `0`，接受 `0` 至 `2147483647` 之间的整数。`limit` 默认为 `100`，接受 `1` 至 `200` 之间的整数。格式非法或超出范围的值会通过共享的有界整数解析器返回 `400 parameter_invalid`。匹配的最后一次认领即使在其截止时间过期后仍可读取自身轨迹；而变更类操作则有更严格的活跃认领要求。

```json
{
  "operations": {
    "context": {"tools": [], "model_defaults": {}},
    "trace": [],
    "position": 0,
    "next_after": null
  }
}
```

上下文（`context`）继承自生成此工具调用的不可变模型声明。由成员独立编排的工具步骤也可在其工具步骤上显式提供 `model_defaults`。`tools` 是完整冻结的工具声明集合（含别名），所有子操作均在该作用域内解析。Runner 条目在其精确的可调用 Schema 旁保留 `route: {kind: "runner", runner_executor_public_id, tool_name}`。MCP 条目保留 `route: {kind: "mcp", connection_public_id, tool_name}`；其子调用在重新校验回答 Agent 的当前人类负责人及[连接可用性](mcp-connections.md)后，在 Nexus 内核中直接执行。路由元数据绝不会发送给模型供应商。`model_defaults` 携带继承的模型、配置参数、指令、上下文压缩策略与失败策略。嵌套的模型选择携带相互独立的 `reasoning_enabled` 与 `reasoning_effort` 控制项（包括显式的 `false` 关闭开关）；详见[模型与供应商发现](models.md#reasoning-selection)。子操作可以收窄可用工具名称列表，但不能添加未声明的工具。既无声明模型也无显式 `model_defaults` 的独立任务无法发起模型子工作；空的工具上下文不允许调用任何子工具。
当存在 `context.environment` 时，其中包含源执行的 `default_runner_executor_public_id`、由 `{runner_executor_public_id, display_name, environment}` 组成的 `executors` 与 `runner_candidates` 列表，以及 `skills: [{name, description, callable, source, executor_public_id}]`。`executors` 包含当前选中的 Runner 以及显式工具路由所引用的全部 Runner；`runner_candidates` 按声明顺序保留合格的候选 Runner，但不会自动导入它们的工具。执行器环境为不透明数据。整个上下文在本次执行期间保持冻结，不会重复拷贝路由或 Schema。

子工作完整保留父任务的发起源（author origin）、审批规则、计费归属以及冻结的工具权限。单个 `tool` 操作直接指定所继承的可调用名称，不设第二个目标选择器。嵌套工具步骤仅在与继承路由完全一致时才允许重复填写 `route`；若尝试更改路由将返回 `tool_route_mismatch`。由模型生成的程序绝不会升格为由成员编排的免审授权。

轨迹（`trace`）按单调递增的任务局部 `position` 交错记录受理（acceptance）与观测（observation）事件。即使在分页未读完时，`position` 也始终表示当前轨迹末尾位置；若后续仍有事件，`next_after` 为本页返回的最后一个位置。在恢复已受理操作的响应时，请拉取全部分页。任何实时任务图状态都不能替代已记录的观测事件。内部数值型数据库主键绝不会出现在该协议报文中。

## 受理单个子操作 {#accept-one-operation}

```http
POST .../operations
Content-Type: application/json

{"claim_token":"…","operation":{"key":"op_0","request":{"kind":"tool","name":"read_file","input":{"path":"README.md"}}}}
```

`key` 为 1–64 个 ASCII 字母、数字、下划线或连字符，必须以字母或数字开头，并在父任务的所有认领世代内全局唯一。`operation.request` 是本端点显式规定的不透明 JSON 对象例外：直接从 JSON 请求体读取，并作为该操作的身份标识持久保留。其完整的规范化 JSON 值（包括被拒绝的字段）都会参与幂等重放匹配，且大小必须符合常规的 `envelope_bound` 上限。外层标识、结构或大小非法时会直接拒绝而不予受理。已识别请求的语义错误会被记录为操作拒绝事件（operation refusal），并可由运行中的程序观测到。未知的顶层请求字段会产生持久化的 `unknown_fields` 拒绝；而工具的 `input` 保持为工具自身的不透明 JSON 载荷。

| 请求类型（`kind`） | 请求字段 |
| --- | --- |
| `tool` | `name`、`input`、可选 `timeout_ms` |
| `model` | 包含公开模型步骤字段的 `input`；`model` 可为模型名称或选择器对象；`tools` 为继承的工具名称列表 |
| `ask` | 包含公开追问步骤字段的 `input` |
| `wait` | 包含公开等待步骤字段的 `input` |
| `steps` | 步骤数组形式的 `input`，或 `{steps: [...]}` |
| `replace` | `input: {operation_key, tasks: [local_key_or_task_key], steps: [...]}` |
| `cancel` | `input: {operation_key, tasks?: [local_key_or_task_key]}` |
| `join` | `input: {operations: [operation_key], until?: "all"\|"any"\|positive_integer, losers?: "cancel"\|"run_out"}` |
| `background` | `input: {steps: [...], lifetime?: "turn"\|"conversation", wake?: "auto"\|"passive"}`，或用于释放已有工作的 `{operation_key, lifetime?, wake?}` |

步骤定义遵循 [Run 语法](runs.md)。单次操作最多包含 64 个编排步骤，并受现有的单任务依赖数与字节上限约束。这些限制仅针对单次提交，而非累计操作数或总工作量上限。批量步骤以原子方式校验并受理；其外部副作用仍作为常规的独立任务执行。局部键（local key）会解析为新分配的任务键，受理回执（`receipt`）中会给出对应的映射关系。不支持原始边操作，也不允许修改当前父任务已受理工作范围之外的节点。

替换操作（`replace`）仅接受所选的尚未启动的未来任务。它会以原子方式发布新批次、重写尚存未来任务的依赖与读取引用，并取消被选中的旧任务。旧任务的定义与结果仍作为历史事实保留。任务派发与替换在同一把锁下决出唯一胜者。已启动的工作会以 `task_already_started` 拒绝，不会发生部分变更。取消已启动的工作属于独立的 `cancel` 操作，并保留已发起副作用固有的不确定性。

每个操作都会在其受理回执中保留结果任务标识。若替换了原操作的最终任务，原操作的观测结果将报告已取消；请观测新的替换操作以获取新结果。重写未来消费者的依赖不会将已有操作或其 Promise 重新绑定到其他结果标识上。

后台启动（`background`）会立即返回受理回执。将已有操作释放到后台会在新回执与观测事件中记录 `released_operations`，而不会为被释放的操作凭空编造结果。仍在运行的任务会继承显式指定的后台 `lifetime` 与 `wake`；已完成的历史任务事实保持不变。后台工作默认采用 `conversation` 生命周期以及父任务的唤醒模式。常规附着子任务的结果不会跨越父任务的最终结果边界；而已释放到后台的结果则遵循现有的唤醒与内核回执邮件（kernel mail）投递规则。

首次受理成功返回 `201`，精确重放返回 `200`：

```json
{"operation":{"type":"operation","position":1,"key":"op_0","request":{"kind":"tool","name":"read_file","input":{"path":"README.md"}},"receipt":{"task_keys":["…"],"result_task_keys":["…"],"steps":[],"keys":{},"background":false}}}
```

若发生语义拒绝，响应中的 `receipt` 会替换为 `refusal: {code, message}`。回执（或拒绝）与所有子任务变更在同一事务中提交。HTTP 响应丢失绝不构成换用新操作标识的理由：以相同的操作标识和请求内容重试会返回已存储的事件；若请求内容发生变化则返回 `409 operation_mismatch`。

## 发布下一条观测事件 {#publish-the-next-observation}

```http
POST .../observation

{"claim_token":"…","after":1}
```

Nexus 会挑选最早受理且已就绪的操作，在将其结果封存（seal）后返回。语义拒绝与后台释放回执会立即就绪；其余结果需等待其权威结果边界达成（包括模型展开与 `join` 汇聚）。

```json
{"observation":{"type":"observation","position":2,"key":"op_0","outcome":{"status":"completed","is_error":false,"output_present":true,"output":"…","content":[{"type":"text","text":"…"}],"structured_content":null,"structured_content_present":false,"error":null,"run_public_id":"…","task_key":"…"}},"position":2}
```

当前若没有就绪操作，则返回 `observation: null`。已记录的业务拒绝使用 `refusal` 替代 `outcome`。批量步骤、`replace`、`join` 与 `cancel` 的结果携带由结果信封组成的 `results` 数组；选择类汇聚还可能携带 `selected`。`is_error` 属于业务数据，本身不会转化为传输层失败或抛出异常。`output_present` 用于区分是否缺失输出；`structured_content_present` 用于区分未提供结构化值与显式传入 JSON `null`（布尔值 `false` 同样原样保留）。`content` 遵循现有的文本与 `resource_link` 契约，产物捕获（capture）持续附着在封存的观测体上。事后对原始子任务输出的修复不会改变已记录的观测事件。轨迹的保留周期由父任务现有的保留期生命周期统一管理。

`join` 会按完成顺序将嵌套的 `join` 展开为其选中的结果信封。已完成的 `all` 汇聚包含失败和已取消的源操作；`any` 与定额（quorum）汇聚即使在落败源稍后完成时，也始终保留已捕获的胜出结果。被取消的 `join` 仅报告其自身的取消状态，不会暴露尚未完成的源操作。

使用较早的 `after` 重试时，若后续已存在记录好的观测事件，则会直接返回紧随其后的那条观测事件，且返回的 `position` 即为该观测事件自身的位置，因此推进游标不会跳过后续已记录的事件。反之，若轨迹位置已发生变化，则返回 `409 operation_position_changed`；此时应重新拉取完整轨迹，切勿自行臆造顺序。HTTP、鉴权或认领失败属于运行时控制面结果，而非可捕获的业务拒绝。

## 在保留执行所有权的同时等待 {#wait-while-retaining-execution-ownership}

返回空观测仅代表一次有限轮询读取，并不意味着完成或失败。执行器应保持其处理程序与取消所有者存活，稍后再次发起观测，并在认领到期前调用常规的 `POST .../extend` 截止时间续期命令。等待子任务、工具审批或人类回答期间，续期并不要求产生任何输出或 CPU 活动。每次获批的续期仍受已宣告超时时间或内核 1 小时上限的约束。`timeout_ms` 是可续期的认领时间窗，而非累计求值时间预算。

处于等待状态的处理程序必须让出子任务所需的本地并发容量，同时保留自身的执行状态；该本地调度由语言或工具运行时自行负责。各类资源限制各司其职：进程级超时或虚拟机计算上限与可续期的认领时间窗相互独立。

一旦执行器或虚拟机消失，Nexus 不会重放父级源码。过期的认领遵循常规副作用画像（effect profile）结算：可重放工作标记为超时以便显式重试；可能已产生外部逃逸副作用的工作则进入 `uncertain`。适配器仅在外部工作自身协议支持重连时，方可检查并重新附着到同一外部工作；响应丢失绝不授权启动替代执行。已受理的操作回执与观测事件仍可读取，但它们并不是运行时检查点（checkpoint）。

暂停（Pause）会冻结 Run 的截止时间时钟。当前认领方仍可观测已受理的结果并续期认领；执行器响应会将冻结的剩余窗口投射到墙上时钟供活跃处理程序参考。暂停期间提交新子操作会返回 `409 execution_paused` 且不予受理；请在等待恢复（Resume）期间保留相同的操作 `key` 与请求体。优雅停止（Graceful Stop）允许继续观测与最终结果结算，但会以 `execution_stopped` 拒绝新的子操作。强制停止（Force Stop）会取消父任务及其拥有的全部子工作。已释放到后台的工作保留其原始的 Run / Conversation Stop 所有权。

## 提交最终结果 {#commit-the-final-result}

使用常规的 `POST .../commit` 内容契约。首次提交成功要求持有有效活跃认领，且不存在任何附着的未观测操作或未完成子工作（显式声明为后台所有权的工作是唯一例外）。若提交失败结果，则会结算父任务并取消剩余的附着子工作；已受理的后台任务保留其自身所有权。已提交的最终结果具有单次写入（write-once）语义：最终认领方的精确重试会返回已存储的结果；提交不同的最终结果则返回 `409 final_result_conflict`。认领过期不会将未提交或结果未知的工作变成成功。

在优雅停止或暂停期间，活跃认领仍可提交最终结果，但这些状态不允许再发起新子操作。强制停止与源执行被切断仍会围栏拦截最终结果的发布。

即使在该认领的截止时间之后，精确重试仍会校验最终认领方身份与令牌；上一代认领的令牌始终视为过期失效。摘要校验覆盖提交的 `content`、结构化值的存在性与具体值、结果类型、结局、错误标志、标题及元数据；JSON 对象键的排列顺序不影响摘要。显式传入 `structured_content: null` 是一个有效值，与省略该字段严格区分。

最终结果中的 `resource_link` 可以引用当前提交执行器自己上传的产物捕获，也可以引用该父任务已封存观测事件中所保留的产物捕获。这使得编排程序能够直接返回由其他子执行器生成的媒体产物。仅仅知道某个上传 ID，或通过其他父任务观测到该上传，均不会获得在最终结果中绑定它的权限。

## 拒绝码 {#refusals}

常规的执行器鉴权与状态码均适用。额外的 `409` 控制面冲突码包括：`operation_mismatch`、`operation_position_changed`、`claim_expired`、`execution_paused`、`execution_stopped`、`pending_children` 与 `final_result_conflict`。`invalid_operation_key`、`invalid_operation` 与 `operation_too_large` 返回 `422`。已受理请求的语义拒绝属于轨迹内事件而非 HTTP 报错，其 `code` 与 `message` 作为持久化的程序可见数据记录在轨迹中。
