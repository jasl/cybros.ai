# 定时调度（Schedules）

定时调度作业（scheduled job）在主会话上保存一段提示词、一份显式执行策略以及一个触发时钟。每当到达触发时刻，Nexus 会在推进调度时钟的同一个原子事务中创建一个全新的普通子会话并接受其首条输入。主会话在此期间可继续正常处理其他对话。子会话的初始执行结果通过主会话输入队列回传；唤醒策略（`wake`）决定成功结果是触发主会话模型回复，还是静默记入历史消息。

单个调度作业自身的路径挂载在 `/agent_api/v1/workspaces/:workspace_public_id/conversations/:conversation_public_id/schedules` 下，适用成员平面鉴权与父会话的访问控制规则：列出与读取要求对父会话具备读取权限；创建、编辑与生命周期控制指令要求具备写入权限。每个调度作业严格归属于该具体父会话。全局索引横跨调用方所有可读会话列出作业；工作区索引将范围收窄至单个工作区；每个作业自身的详情与控制入口则始终位于其所属会话路径下。管理员角色不会额外授予会话内容访问权。

人类控制台通过浏览器登录会话（Session）查看调度作业并调用 `pause`、`resume`、`run` 与 `cancel`；调度作业的创建与编辑则归属成员平面上的应用程序与 SDK。浏览器操作流程见[管理定时任务与结果](../../operate/schedules.md)；完整的策略字段契约由以下成员平面 API 定义。

```http
GET   /agent_api/v1/schedules
GET   /agent_api/v1/workspaces/{workspace_id}/schedules
GET   /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/schedules
POST  /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/schedules
GET   /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/schedules/{job_id}
PATCH /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/schedules/{job_id}
POST  /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/schedules/{job_id}/pause
POST  /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/schedules/{job_id}/resume
POST  /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/schedules/{job_id}/cancel
POST  /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/schedules/{job_id}/run
GET   /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/schedules/{job_id}/executions
```

| 方法 | 路径后缀 | 返回结果 |
| --- | --- | --- |
| `GET` | `/schedules` | 跨所有可读会话返回 `{schedules: [...], pagination: {next_after}}` |
| `GET` | `/workspaces/{workspace_id}/schedules` | 跨该工作区内所有可读会话返回 `{schedules: [...], pagination: {next_after}}` |
| `GET` | 空（会话级集合） | `{schedules: [...], pagination: {next_after}}` |
| `POST` | 空（会话级集合） | `201 {schedule: {...}}`；要求提供 `Idempotency-Key` 请求头 |
| `GET` | `/:public_id` | `{schedule: {...}}` |
| `PATCH` | `/:public_id` | 乐观锁编辑；要求提供 `schedule.expected_lock_version` |
| `POST` | `/:public_id/pause` | 暂停后续触发 |
| `POST` | `/:public_id/resume` | 从下一个未来触发时刻起恢复调度 |
| `POST` | `/:public_id/cancel` | 永久取消后续触发，并移除最近一次仍在排队中的计划输入 |
| `POST` | `/:public_id/run` | 在常规时钟之外立即启动一次执行 |
| `GET` | `/:public_id/executions` | `{executions: [...], pagination: {next_after, last_cursor}}` |

## 列出调度作业 {#list-jobs}

### 端点 {#endpoint}

使用上表中的全局索引、工作区索引或会话级索引路由。

### 请求 {#request}

三个索引接口均接受 `status` 过滤：`active`、`paused`、`canceled` 或 `completed`；省略或传空值则包含全部状态。全局索引还接受 `workspace_public_id` 以限定单个可读工作区。过滤条件在有界的 `limit`、`after` 与 `order` 键集分页之前生效；`limit` 默认为 25，最大为 100。

### 响应 {#response}

返回 `{schedules: [...], pagination: {next_after}}`。每行均携带 `workspace_public_id` 与 `conversation_public_id`，客户端可直接据此拼装嵌套的详情与控制路由。

### 状态码 {#status-codes}

合法列表查询返回 `200`。不可读的工作区或会话返回 `404 not_found`。未知的状态值或无效游标返回 `400 parameter_invalid`。

## 调度意图与时间规则 {#intent-and-rules}

创建与编辑统一使用 `schedule` 包装信封：

```json
{
  "schedule": {
    "name": "Morning mail",
    "prompt": "Summarize unread email and report the important items.",
    "rule": {"kind": "daily", "local_time": "09:00", "time_zone": "Asia/Shanghai"},
    "model": {"model": "provider/model", "reasoning_enabled": true, "reasoning_effort": "medium"},
    "configuration": {},
    "tool_names": ["mail_search"],
    "approval_mode": "ask"
  }
}
```

创建时 `prompt` 与 `rule` 为必填项；`name` 可选，最长 255 个字符。可选的 `answering_user_public_id` 指定合资格的回答方 Agent，省略时沿用父会话当前的回答方。可选的 `speaker_public_id` 保留由创建者管控的渠道发言人身份。`configuration`、`tool_names` 与 `approval_mode` 遵循常规会话输入入口的校验与权限收窄规则：空工具数组 `[]` 保持无工具；`tool_names` 传 `null` 则使用该调度保存的完整 Agent 配置工具集。

省略 `model.model` 时从所选回答方解析：若父会话带有已捕获的执行默认配置且回答方相同，则直接捕获父会话当前的模型与选择意图；普通会话或显式更换了不同回答方时，则解析所选 Agent 的常驻默认模型。显式传入 `model.model`（即便值恰好等于默认模型）也会记录一条显式路由绑定约束，除非请求同时传入了自定义的 `model_selection` 对象。

`model_selection` 与 `fallback_models` 采用与[会话输入模型选择](conversation-inputs.md)相同的结构。创建时若省略回退列表或传 `null`，系统会捕获所选配置的有序回退模型列表；传 `[]` 禁用回退；传入具体数组则整表替换。保存的模型、选择意图与回退列表将持续作用于每一次触发，即使父会话此后修改了模型或预设（Preset）也不受影响。创建作业时会将所选回答方的执行配置声明与记忆上限一并保存在该调度记录上：同回答方作业优先捕获父会话已捕获的声明（若存在），否则捕获所选 Agent 当前的常驻声明；后续每次定时派生的子会话均接收这份保存的配置快照。

编辑（`PATCH`）时，省略的策略字段保留已保存的原值。传入 `model_selection` 对象会替换选择意图；在不传 `model_selection` 的情况下修改完整模型引用会记录新的显式路由约束，而仅修改推理控制项则保留原有选择意图。传入 `fallback_models` 数组会替换列表，传 `[]` 禁用回退，传 `null` 则恢复为已保存配置声明的默认回退列表。编辑时若更换为不同的回答方 Agent，会为后续触发重新捕获新 Agent 的常驻声明。

模型上相互独立的 `reasoning_enabled` 与 `reasoning_effort` 控制项遵循[模型与供应商发现](models.md#reasoning-selection)规则。编辑请求可以仅发送 `model: {reasoning_enabled: false}`，在保留已保存模型引用与推理强度的同时单独切换开关。省略控制项或传 `null` 会保留当前设置，除非同一次编辑更换了模型（新模型从其自身默认推理参数起步）。调度作业上的 `model` 投影展示的是已保存的意图；子会话实际回复上的模型投影则报告当次执行实际生效的模型。

创建时若同时传入 `source_run_public_id` 与 `source_task_key`，用于指向主会话托管的某个源任务。这对不可变的弱引用仅作来源溯源记录：该历史源执行并不拥有调度作业未来的生命周期，停止源执行不会取消已创建的定时调度。

支持三种时间规则（`rule`）形态：

| `kind` | 字段 | 含义 |
| --- | --- | --- |
| `once` | `run_at` | 带显式 UTC 时区偏移量的未来 ISO 8601 时间点 |
| `interval` | `every_seconds`, `starts_at` | 带锚点起点的固定整数秒间隔，范围 `60` 至 `31,536,000` 秒 |
| `daily` | `local_time`, `time_zone` | IANA 时区名称下的每日 `HH:MM` 本地时间 |

一次性（`once`）触发时刻在创建或重置时钟时必须严格晚于当前时间（普通会话输入入口对轻微过去时间的宽容度在此不适用）。周期（`interval`）规则的 `starts_at` 允许落在过去，系统会以它为相位锚点推算下一个未来触发点。初始设定或显式重置后的下一次触发时间不得超出常规输入的未来 10 年上限。时间戳规则统一归一化为最多保留六位小数的 UTC 时间。每日（`daily`）规则在夏令时跳变缺失窗口内会跳过当天不存在的本地时间；遇到夏令时回拨导致本地时间重复出现时，仅在第一次出现时触发一次。若想恢复一个已过期的 `once` 一次性作业，请新建作业，或在暂停状态下先编辑更新其 `rule`。已处于 `completed` 或 `canceled` 终态的作业不可编辑，也不可恢复。

## 派发与生命周期管理 {#dispatch-and-management}

每分钟固定运行一次的巡检任务通过有界游标扫描到期索引行；若某次入队意外丢失，后续巡检会自动补齐恢复。父会话行锁将到期派发与编辑、暂停、取消操作严格串行化。同一到期时刻的重复投递只会创建一个子会话。经历停机恢复后，停机期间错过的多次周期触发会合并（coalesce）为一次执行，并将 `next_run_at` 直接推进至下一个未来时刻。

单个调度作业在同一时刻最多只允许存在**一个未完成的执行**。如果上一次派生的子会话其计划输入仍在排队、或其初始执行仍在运行中，新到期的周期触发会直接推进时钟而不启动第二个子会话，同时记录 `last_error_code: "execution_in_progress"`。每个新建子会话继承父会话当前的记忆上下文、访问控制载体、默认 Runner 与计费主体；而提示词、模型、工具收窄列表、审批模式与回答方则严格使用作业保存的显式意图——权限变化或输入策略不可用绝不会静默放宽该意图。子会话创建后，用户在其中发起的后续独立对话或手动重新生成不会阻塞该调度作业的下一次周期触发。侧边会话（Side conversation）不能挂载定时调度作业。

`pause` 仅冻结未来的计划触发，不影响已获准入的在途执行。`cancel` 除永久终止后续触发外，还会在最近一次子会话的计划输入仍处于排队未消费状态时将其一并移除；若该输入已经物化为 Turn，正在运行的子会话则交由常规的会话/Run 停止接口管控。对已处于目标状态的作业重复调用 `pause`、`resume` 或 `cancel` 均保持幂等。乐观锁版本过期返回 `409 stale_object`；试图编辑或恢复已终结（`completed` / `canceled`）的调度作业返回 `422 schedule_finished`。

编辑校验直接比对作业当前的真实 `lock_version`：自动派发、手动 `run` 以及记录派发错误均可能递增该版本号（即使编写的策略字段本身未变）。遇到冲突时，客户端应保留本地草稿并拉取审阅最新版本后再行重试，严禁静默覆盖乐观锁前置条件。仅修改提示词或名称等文本字段不会重置时钟；修改 `rule` 会重新计算触发时钟（若作业原本处于 `paused` 状态，更新规则后仍保持暂停）。

在活跃工作区中，归档父会话会阻止新建调度、手动 `run` 以及到期时钟派发，但保留既有写入权限以允许编辑、暂停、恢复与取消既有作业。处于归档中或已归档的工作区拒绝常规写入；恢复工作区后按正常活跃态规则恢复运行。

`run` 在常规时钟之外立即启动一次执行：使用该作业保存的提示词、模型、工具收窄、审批模式、回答方以及创建者权限派生完全同构的子会话，并将 `scheduled_for` 记为本次请求到达时间。`active` 或 `paused` 状态的作业均可调用 `run`（需具备父会话写入权限）。调用 `run` 不会改变规则的 `next_run_at` 与作业自身的 `status`，因此周期性作业届时仍会按计划触发，一次性作业也继续保持待触发状态。同一时刻最多一个未完成执行的规则同样适用：当上一个子会话仍在排队或运行时，`run` 返回 `409 execution_in_progress` 并将该错误码记入 `last_error_code`。对 `canceled` 或 `completed` 作业调用 `run` 返回 `422 schedule_finished`。成功响应返回携带最新 `last_execution` 的作业对象。

调度作业状态包括 `active`、`paused`、`canceled` 与 `completed`。其中 `completed` 仅表示一次性（`once`）时钟已完成派发——其派生的子会话此刻仍可能处于排队、运行、阻塞挂起、失败或已完成状态。执行失败归属该具体子会话，不会导致周期性调度作业被自动取消。

## 执行记录投影与结果回调 {#execution-projection-and-callbacks}

调度作业资源包含 `workspace_public_id`、`conversation_public_id` 及其他关联 UUID、已保存的 `agent_configuration`、`model_selection` 与 `fallback_models`、所属父会话当前的 `conversation_title`（可空，便于跨会话列表展示）、`status`、`lock_version`、`next_run_at`、`last_enqueued_at`、`last_input_public_id`、`last_error_code`、`last_execution` 以及创建/更新时间戳。确定性响应契约样本见 `contracts/nexus/v1/schedules.json`。

`last_execution` 与执行历史列表均遵循调用方对每个子会话的当前读取权限，并自动过滤已软删除的子会话。若最新派生的子会话对当前调用方不可见，`last_execution` 返回 `null`，而作业自身记录的最近接受输入快照保持不变。

创建与更新均接受 `schedule.wake`，取值为 `auto`（创建默认值）或 `passive`。作业对象展示当前的默认 `wake` 值；每次派生的子会话在派发瞬间捕获该值，且子会话的初始执行 Run 可在运行期通过 `manage_schedule` 覆盖当次唤醒策略。执行记录上的 `wake` 报告该次执行最终选定的成功唤醒策略：`passive` 成功结果会向父会话追加一条带来源关联的静默 `message` 而不调用父会话模型；`auto` 成功结果则会请求一轮 `direct_reply` 模型回复。任何仍负有未结回调义务的终态非成功结果（失败或取消）始终会请求父会话回复；处于可修复挂起态的执行会一直在执行记录上保持可见直至完成修复。

每条执行记录行包含 `child_conversation_public_id`、`input_public_id`、`turn_public_id`、`variant_public_id`、`run_public_id`、`scheduled_for`、`wake`、`status` 与 `created_at`。其中 `input_public_id` 自原子诞生起即存在；在输入物化之前，`turn_public_id`、`variant_public_id` 与 `run_public_id` 均为 `null`；无工具的直接回复拥有 Turn 与模型调用记录，但可能自始至终没有 Run（此时 `run_public_id` 保持为 `null`）。`scheduled_for` 为名义计划触发时刻，而 `created_at` 为子会话实际创建时间。

`variant_public_id` 精确锁定初始定时生成的候选回答（或其自动供应商回退采样），事后的人工编辑、重新生成或切换激活候选均不会改变该指针。可通过[读取单个候选接口](conversation-turns.md#read-one-candidate)在子会话当前访问权限与轮次可见性规则下直接读取该候选回答；读取底层 Run 详情则需单独校验当前 Run 读取权限（候选回答本身可能在无权读取 Run 明细时依然可读）。

调度作业列表与执行记录列表均采用有界不透明键集分页。执行记录列表还会额外返回指向当页最后一行的 `last_cursor`（即使当页未满上限也会返回；空页则原样保留请求传入的 `after` 检查点），方便客户端增量轮询新派生的执行而无需重放旧子会话。如需追踪某个已发现子会话内部的实时进展，请直接轮询或订阅该子会话自身。

结果回调始终保留最初定时执行的回答文本（含自动供应商回退结果），后续人工编辑或重新生成的文本绝不会冒名顶替。待投递报告在成功转发回父会话前会一直保留其执行明细；父会话接受输入与子会话 Turn 打上已转发印记在同一事务内原子提交，确保故障恢复重试绝不会投递重复报告。若遇到父会话输入队列满载或权限暂时不可用，报告会保留在待转发队列中等待后续重试。即使日后执行明细超过保留期被回收，自动供应商回退留下的持久化最终结果依然决定该次执行的投影状态。

回调中的 `callback_result` 精确锁定该子工作方的会话、已接受输入、轮次与最终候选回答 UUID，以及最初发起请求的主体；物化后的回调在父会话 Turn 的 `callback_sources` 中保留完整描述符，子工作方的 Input UUID 继续充当其独立的任务标识。多个彼此兼容的子工作方最终结果可合并由同一轮父会话回复消费：合并前会逐一核验每个来源，消费落定后再停止其中某个源不会取消该合并回复。针对单个工作方的外部渠道投递仍只输出其自身固定的正式结果，而合并报告留在主会话内。批处理合并与溯源契约详见[内核回执投递（Kernel mail）](conversation-kernel-mail.md)。

面向模型的 `<task_result>` 信封标明调度作业 UUID、子会话 UUID、结果状态以及精确到六位小数的 UTC ISO 8601 名义触发时间 `scheduled_for`。在答案正文之前，`<prompt>` 行展示所保留的当次初始接受请求的前 80 个字符（采用与正文一致的窄化转义规则）。即便该调度最初是通过不留聊天消息的管理指令创建的，这行来源简报依然可用；事后修改作业的 `prompt` 或 `rule` 不会改动已触发实例的来源简报。注意 `<prompt>` 仅是有界的身份辨识提示，既非完整任务全文，也不保证前 80 个字符内一定包含一次性或周期性字样；`scheduled_for` 同样只是名义计划时间，而非实际开始运行或完成时间。

处于可修复 `needs_attention` 挂起态的子会话暂不产生最终回调；修复该初始执行后仍可正常产出并回传结果。若人工编辑直接替换了挂起中的初始回答，原执行会被停止，其待定回调按常规源停止规则处理。删除接收方主会话或其所属工作区会自动解除待投递报告的保留义务。

回调的持久化来源印记指向子会话实际执行的 Run（存在时），绝不会指向当初创建该调度作业的老 Run；对于无工具直接回复，子会话公开 UUID 即为精确来源标识。主会话通过其常规输入队列消费回调，回调入队本身不会插队绕过主会话当前正在进行中的回复。

派生出的执行子会话本身是可复用的普通会话：父会话日后向它追加排队的 `request` 会开启一份独立的回复义务（关联到新发起的源 Run 与 Task，并按新请求的回答方、模型、工具、审批与唤醒策略回传），既不会覆盖当初的定时回答，也不会把原定时触发重新变回“未完成”。向子会话发送普通 `send` 不产生回传义务；发送 `steer` 则并入当前正在进行的轮次及其原有义务。人类成员在子会话中直接进行的独立对话、第三方发起的请求或孙会话的回调均留在子会话本地，绝不会自动变成另一份发往主会话的定时报告。

创建与编辑调度作业同样支持传入 `executor_contexts`；其结构与继承规则详见[已捕获的执行器上下文](run-steps.md#captured-executor-context)。
