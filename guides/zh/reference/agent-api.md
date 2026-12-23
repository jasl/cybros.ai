# Agent API v1

状态：已实现的 Agent API 各资源的现行生效契约。

Agent API 是挂载在 `/agent_api/v1` 下的 JSON 接口面，围绕智能体的核心工作组织：发现可用模型、管理会话与业务内容，以及协调任务执行与结果收敛。下方各资源参考页详细定义了每个端点族的请求格式、响应结构、权限规则与生命周期行为。

如需完成首次集成，请先阅读 [Agent API 快速开始](../build/quickstart.md)。关于如何在任务分支、子会话、独立循环与定时任务之间做架构选型，请参阅 [DAG 与代码编排](../build/orchestration.md)；关于如何在执行边界触发执行器工具，请参阅[生命周期钩子](../build/lifecycle-hooks.md)。这些开发指南与下方的规范参考共同描述当前产品能力。

对话与工作 WebUI 使用其所属 Agent 自身的控制面，再由 Agent 内核客户端调用本 API 家族。人类个人设置与管理员系统设置归属 [Platform API](platform-api.md)；浏览器对该 API 家族的直接调用仅限于设置页面。

## 请求规范 {#requests}

所有请求仅接受 Bearer 令牌认证。请发送 `Authorization: Bearer <credential>` 与 `Accept: application/json`。二进制下载资源（如[会话诊断导出](agent-api/conversation-export.md)）在各自页面单独声明成功响应的媒体类型。携带 JSON 请求体时须同时发送 `Content-Type: application/json`。本 API 家族遵循 Rails HTTP Token 语法，因此也兼容 `Token` 认证方案，推荐使用 `Bearer`。

所有资源 `public_id` 值及其外键引用均为 UUIDv7 字符串。模型引用、供应商标识符、工具名称与任务键（task key）使用各自资源的命名词表。以 `*_at` 结尾的资源时间戳默认采用整秒精度的 ISO 8601 UTC 格式（如 `2026-09-05T12:00:00Z`），除非具体资源契约另有规定；特别地，[定时任务规则](agent-api/schedules.md#intent-and-rules)内部编写的时间戳字符串保留 6 位小数秒精度。

本 API 家族在双向交互中绝不接受也不会下发 Cookie：这里不存在浏览器 Session，浏览器 Session 也绝不能用于授权本接口面。

## 身份认证与权限平面 {#authentication-and-planes}

每一枚 Bearer 凭据都严格解析到**唯一一个权限平面（authorization plane）**，该平面在凭据签发时即已冻结。系统不设细粒度 `scope` 词表——凭据所属的平面即代表其全部权限边界。

| 平面（Plane） | 前缀 | 含义 | 可访问范围 |
| --- | --- | --- | --- |
| `member` | `sk-cybros-api-v1-` | 当前行动 User 的成员与业务数据权限 | 成员平面资源，含 [Profile](agent-api/profile.md) |
| `executor_transport` | `sk-cybros-api-v1-` | 某一特定代数（epoch）下单一投递地址的身份证明 | 执行器传输资源，含 [Executor](agent-api/executor.md) |

向另一平面的端点出示凭据会被**直接拦截并返回 `401`**。服务端绝不会将其降级接纳，且错误响应绝不透露凭据被拒的具体原因：跨平面误用、已吊销、已被代数围栏（epoch fence）拦截与已过期的凭据在响应上刻意保持不可区分。所有情况的处置方式一致——出示目标平面当前有效的凭据，或重新配对连接。

受保护资源的认证失败响应均附带 `WWW-Authenticate: Bearer realm="Nexus"`。缺失凭据与凭据被拒返回相同的质询头，JSON 错误码统一为 `unauthorized`。

人类负责人（steward）可分别为成员平面和执行器传输平面独立签发静态 [Agent API 密钥](platform-api/agent-api-keys.md)。静态密钥无自然过期时间，也不建立刷新链（refresh lineage）。仅需成员平面能力的 Agent 无需创建执行器地址。吊销单把密钥不会影响其余密钥继续生效；使用已吊销密钥的后续请求立即返回 `401`。

OAuth 连接会根据所选注册分支签发对应凭据包，并在令牌响应中指明主凭据所属的平面（详见[设备码流程](oauth/device-flow.md)）：

- **Agent 连接**同时产出两个平面的凭据：它始终会为该 Profile 建立唯一投递地址，因此应用进程同时持有成员平面凭据*与*执行器传输平面凭据。该地址代表能力就绪，而非必然存在排队任务的承诺——纯对话或角色扮演类 Agent 完全可能合法地接收零个 Task；
- **Runner 或工具提供方（tool provider）连接**仅产出执行器传输平面凭据，因为这类机器执行器只是任务投递地址，而非业务成员主体（principal）。

因此，执行器在启动自举阶段绝不会调用成员平面端点。独立 Runner 没有成员凭据，但仍需获知自身对应的投递地址信息——这正是 [Executor](agent-api/executor.md) 端点所回答的内容。

这两个平面在设计上拥有彼此独立的生命周期。成员凭据随所属 User 的权限一同失效。对于 Agent 而言，完整的成员平面权限要求其 Profile 处于 `active` 状态且通过 `steward_live?` 校验：即同账户下的人类负责人处于活跃状态，且 Profile 记录的 `applied_steward_shutdown_generation` 等于负责人的 `managed_resource_shutdown_generation`。移除 Agent 会同步吊销其成员访问权与 Agent 传输凭据：Executor 地址记录本身保留为活跃，但旧凭据立即返回 `401`，关联工作则在后台异步强制停止；独立注册的 Runner 及其凭据不受影响。恢复（Restore）Agent 不会等待后台清理结束，也不会复活旧凭据；重新连接可恢复同一 Profile 并以全新凭据重新配对其保留地址。

移除担任控制方的人类成员还会额外递增持久化的受管资源关停代数（shutdown generation）。即使不存在执行器地址，Profile 侧的代数不一致也会立即围栏拦截其成员/数据访问与新任务准入；随后异步收敛过程会正式移除该 Profile 并确认该代数快照，同时执行上述 Agent 凭据切断与关联工作异步强停。受管机器执行器则维护独立的 `applied_human_shutdown_generation`：在代数落后期间，执行器不再接受新任务，仅允许既有绑定传输通道在有界异步关停收敛至数据安全终态/证据落盘前短暂保留，随后推进其 `credential_epoch` 并确认关停代数（注：该短期保留传输规则不适用于已移除 Profile 的 Agent 凭据）。此外，传输凭据也可因令牌、刷新链或地址被显式吊销、自然过期或代数推进而单独失效。因此，同时持有双平面凭据的程序在正常协调期间完全可能观察到其中一个平面已失效而另一平面仍存活，这并非状态矛盾。

## 错误响应 {#errors}

由控制器处理的业务与协议错误统一使用与 Platform API 相同的单层 JSON 封装：

```json
{
  "error": {
    "code": "unauthorized",
    "message": "Unauthorized"
  }
}
```

| 状态码 | 错误码 | 含义 |
| --- | --- | --- |
| `401` | `unauthorized` | 未提供凭据，或当前平面不接受该凭据 |
| `429` | `rate_limited` | 调用方请求配额已耗尽；`Retry-After` 为需等待的整秒数 |

[Profile](agent-api/profile.md) 与 [Executor](agent-api/executor.md) 是由当前出示凭据直接唯一定位的单例自视图资源，因此永远不会返回 `404`。按标识符寻址的资源（如 [Workspaces](agent-api/workspaces.md) 与 [Store entries](agent-api/store-entries.md)）在各自页面定义其 `404` 语义：作用域查询未命中、无权访问被隐藏（concealed）以及已墓碑化的记录在外部表现上完全一致。

未捕获的应用异常或上游网关故障不属于本 JSON 契约范围：`5xx` 响应体可能是 JSON、非 JSON 或空正文，客户端应直接通过 HTTP 状态码分类处理。

## 命令与重试幂等 {#commands-and-retries}

所有状态变更请调用文档声明的资源与命令端点。`201` 表示资源已同步创建完成；`202` 表示工作已被受理，其后续执行结果需通过读取或事件流另行观察。无论是输入提交成功还是执行器认领成功，都不代表对应的 Turn 或 Task 已经执行完毕。执行器进度上报（progress）是一个明确例外：其 `202` 仅确认收到一帧瞬态进度（可能因限频被直接丢弃），绝不代表持久化工作。

凡是支持 `Idempotency-Key` 请求头的端点，在网络中断丢失响应后，请使用完全相同的幂等键与原始请求重试。幂等键的作用域、保留期、请求参数匹配校验及当前权限复核规则以各资源页契约为准。请勿假设所有 `POST` 接口都无条件可重试，也请勿假设重放响应一定会把状态码改为 `200`。

创建 Workspace、创建 Conversation、分叉（fork）Conversation、创建 Input 以及在 Workspace/Conversation 宿主上创建 StoreEntry 时，重放请求会原样返回首次执行的状态码与响应体。这类基于回执的响应在首次实际执行时附带 `Idempotency-Replayed: false`，在获准重放时附带 `Idempotency-Replayed: true`（Ruby SDK 据此暴露 `replayed?` 标记）。创建 Run 与创建 InferenceRequest 各自拥有文档声明的重放响应规则；Task 结果结算则依靠认领令牌（claim token）与终态回执保证幂等。

HTTP `limit` 查询参数在省略或为 `null` 时使用各资源文档声明的默认值；被 Strong Parameters 过滤剔除的请求体字段保持与省略字段相同的语义。格式非法、非正数或超出允许上限的标量参数一律返回 `400 parameter_invalid`，绝不会静默截断。常规键集列表、时间线窗口、事件重放、执行器追踪与记忆搜索各自保有独立的上下界与游标规则。

## HTTP 与实时流协同 {#http-and-realtime}

HTTP 接口掌握业务写命令、权威当前状态与保留期内的历史事件重放；ActionCable 实时通道仅用于降低投递延迟——WebSocket 连接保持打开既不证明当前有任务可领，也不证明执行已成功或每一帧都未丢失。

| 流名称（Feed） | 用途 | 断线与丢帧恢复方式 |
| --- | --- | --- |
| `events` | 带资源内递增序号的持久化资源事件 | 从上次成功消费的游标发起 HTTP 事件重放；若历史事件已超期清理，则直接读取当前资源状态重建。 |
| `lifecycle` | 持久化状态变更与人工介入请求的过滤视图 | 调用同一资源的 HTTP 事件重放接口，按需在客户端过滤返回事件。 |
| `transcript` | 文本流增量（deltas）、重置信号与落定文本快照 | 通过 HTTP 读取当前 Turn Variant 或 Task 输出；此类流帧无服务端重放日志。 |
| `progress` | 临时工具输出与子进程标准输出流 | 重连后继续接收后续新帧；最终权威结果以持久化的 Task 结果为准。 |
| Executor inbox notifications | `work_available` 与 `work_canceled` 低延迟唤醒提示 | 轮询 HTTP 收件箱列表及当前持有认领的状态接口。 |

不同资源支持的流名称与载荷结构各有差异，请以对应资源页声明的频道标识符与订阅参数为准。特别注意：宿主为 Conversation 的 Run 会将其事件发布在所属 Conversation 的流上。

实现可靠的持久化跟随者（durable follower）时：先等待实时订阅确认成功并在内存中缓冲实时到达的事件，同时从本地保存的游标起拉取 HTTP 事件重放，直至追平首包响应给出的已提交水位线 `watermark`；按资源身份与序号归并去重，且仅在业务消费成功后再推进本地持久化游标。请始终将服务端游标视为不透明字符串；`watermark` 只是追赶截止边界，切勿自行拼接伪造游标。断线重连时重复同一套追赶归并流程即可。Ruby SDK 的[可靠事件流跟随器](../build/events-and-streaming.md#a-durable-follower)已内置实现该协调协议。

持久化事件流与文本增量流（`transcript`）彼此独立：终态事件可能在最终文本快照之前到达、之后到达，甚至在无快照帧的情况下单独到达。一旦客户端观察到终态但尚未收到落定文本快照，应立即通过 HTTP 读取权威文本并替换本地拼接草稿；异步回填前请再次核对 Turn、Variant 或 Task 身份，防止旧回答覆盖用户新切换的候选。遇到保留期过期导致的事件序号断层时，同样应通过读取当前资源状态完成对账，重放接口无法重建已过期的历史事件。

执行器即使已建立实时订阅也必须保持低频兜底轮询：每次有界收件箱扫描都应完整排空至末尾，再从头发起下一轮扫描，实时通知仅用于提前唤醒下一次扫描。认领（claim）、续期（extend）、提交结果（commit）与取消判定始终通过 HTTP 完成。认领恢复机制详见[执行器收件箱](agent-api/executor-inbox.md)，会话流载荷与保留期规则详见[会话（Conversations）](agent-api/conversations.md)。

## 速率限制 {#rate-limits}

限流配额**按具体资源独立核算，而非整个 API 家族共享一套计数器**：耗尽某一资源的配额不会波及其他资源。每项资源维护两个固定 1 分钟窗口计数器：

- 每个请求首先扣减宽泛的源 IP 兜底上限（source-IP backstop），额度为该资源常规配额的 100 倍；
- 常规资源配额默认为**每分钟 6,000 次请求**。凭据解析成功后，按非敏感的 `AccessToken.public_id` 独立计费；缺失、格式错误、未知、已过期、已吊销或跨平面的凭据回退按源 IP 计费。

该默认配额专为共享同一凭据并发工作的多智能体场景设计，属于准入保护预算而非吞吐量保证。调用频率或渲染成本特殊的资源单独声明其配额：

| 资源 | 每分钟上限 | 设计原因 |
| --- | --- | --- |
| Conversation、Run 与 InferenceRequest 的 `events` | 6,000 | 支撑事件重放与有界轮询；配合实时订阅可减少轮询压力。 |
| Store entries（profile、workspace、conversation） | 6,000 | 应用状态通常在外部副作用前落盘提交；读写操作共享该资源配额。 |
| `inference_requests` | 6,000 | 覆盖每次创建及有界列表/状态轮询；单页最多返回 100 条当前投影，前向键集游标不会回头重访更早的运行中记录。 |
| Executor claim status（`GET`） | 600 | 为并发持有的认领恢复遗漏的取消通知；认领动作 `POST` 拥有独立的 6,000/分钟配额。 |
| Executor `progress` | 10,000 | 同时受单内核进程每键每 250 ms 最多一帧限制；超频帧确认接收后直接丢弃。 |
| Upload 缩略图与预览生成 | 30 | 独立限制派生图像生成开销，不影响常规附件下载读取。 |
| 其他所有端点 | 6,000 | 含免写入的 `inference_requests/input_estimate` 预估接口与 `inference_requests/{id}/cancellation`。 |

两层计数器键均不包含原始 `Authorization` 请求头、Bearer 密钥明文、令牌摘要或查找密钥。因此同一有效凭据的不同请求头大小写/方案拼写共享同一配额，攻击者也无法通过构造随机无效 Authorization 值刷出新桶。同一 NAT 出口后的不同有效凭据各自拥有独立的常规配额；源 IP 兜底上限作为粗粒度防滥用天花板，允许同一出口下 100 个调用方同时跑满常规配额，仅在超大型共享 NAT 环境下才可能共同触及。任一计数器耗尽均返回上述 `429` 错误封装与 `Retry-After: 60`。

## 读取语义 {#read-semantics}

本 API 家族中的所有读取响应都是某一时刻的组合快照投影，而非实时可变句柄。每个独立采样计算的区块都带有各自的 `measured_at` 时间戳；客户端绝不能将某次读取观测值当作后续写操作的前置保证——每个写命令端点都会在执行事务内自行评估实时权限与状态。

认证成功可能会异步刷新凭据上非权威的 `last_used_at` 采样时间。执行器认证以及精确绑定到同一地址与当前代数的令牌刷新，最多每分钟更新一次执行器的 `last_seen_at`：该字段仅代表“当前代数地址曾发生通信接触”，既不等同于在线状态、健康度、凭据完备性或 Task 执行成功，也不作为任务派发门控，且更新它本身不会改动刷新令牌族的 `last_used_at`。旁边的 `presence` 字段反映经过心跳（pong）校验的实时执行器收件箱 WebSocket 连接状态——订阅打开期间为 `online`、断开后但有过接触记录为 `offline`、从未接触过为 `not_yet_seen`——同样仅供界面展示，绝不作为派发门控。任何读取操作都绝不会延长有效期、轮换密钥或自动修复业务状态。

## 资源目录 {#resources}

- [Profile](agent-api/profile.md) — 成员平面：当前凭据代表哪位成员行动、响应哪个标识名（handle）及其专属键值存储。下属子页面分别定义[Agent 配置声明](agent-api/profile-configuration.md)、[命名 Agent](agent-api/profile-agents.md)、[个人记忆集合](agent-api/profile-memory.md)与[提示词文档](agent-api/profile-prompt-documents.md)。
- [Runs](agent-api/runs.md) — 成员平面：任务粒度（task-grained）的 DAG 执行资源、查询入口与人工裁决动词。下属子页面分别定义[步骤语法](agent-api/run-steps.md)、[工具目录与别名](agent-api/run-tools.md)、[编排工具](agent-api/run-orchestration.md)、[状态与失败策略](agent-api/run-statuses.md)、[审批规则](agent-api/run-approval.md)、[上下文压缩](agent-api/run-compaction.md)与[事件与流](agent-api/run-feeds.md)。
- [Attention](agent-api/attention.md) — 成员平面：跨 Workspace 聚合的可读或可操作待裁决 Task 队列。
- [Work report](agent-api/work-report.md) — 成员平面：当前 Run 状态计数、周期活动统计，以及归属于当前可读 Conversation 的用量汇总。
- [Work analysis](agent-api/work-analysis.md) — 成员平面：按模型分组统计与延迟分位数、保留期内的 Run 队列分析及当前工具执行明细。
- [Prompt assembly](agent-api/prompt-assembly.md) — 组装轮次时的提示词编译规则：区块顺序、插槽与宏（macros）以及模板语法。
- [Tool assembly](agent-api/tool-assembly.md) — Agent 成员平面：预览显式工具来源与指定 Runner 组合编译出的工具声明与环境信息。
- [Conversations](agent-api/conversations.md) — 成员平面：会话核心资源、默认回答者与访问控制载体、列表筛选、归档、删除、子智能体、分叉与侧边分支。下属子页面分别定义[会话输入](agent-api/conversation-inputs.md)（含[输入字段详解](agent-api/conversation-input-fields.md)与[内核回执投递](agent-api/conversation-kernel-mail.md)）、[轮次与候选](agent-api/conversation-turns.md)、[上下文估算](agent-api/conversation-context.md)、[会话记忆](agent-api/conversation-memory.md)与[事件与实时流](agent-api/conversation-feeds.md)。
- [Conversation history](agent-api/conversation-history.md) — 成员平面：可见历史上下文的关键词搜索与有界字段分段读取。
- [Conversation reasoning](agent-api/conversation-reasoning.md) — 成员平面：已完成候选回答所保存的推理轨迹窗口读取。
- [Execution retention](agent-api/execution-retention.md) — 执行明细到期回收后仍保持可读的数据边界说明。
- [Schedules](agent-api/schedules.md) — 成员平面：一次性或周期性定时指令、独立子会话执行与异步结果回调。
- [Workspaces](agent-api/workspaces.md) — 成员平面：工作区集合、所有者管理、串行生命周期转换、工作区角色设定与工作区级记忆作用域。
- [Store entries](agent-api/store-entries.md) — 成员平面：挂载在工作区、会话以及当前成员自身 Profile 上的有界命名空间 JSON 当前值存储。
- [InferenceRequests](agent-api/inference-requests.md) — 成员平面：直接模型调用、输入 token 估算、执行状态、用量记录、事件重放与实时流。
- [Uploads](agent-api/uploads.md) — 为会话输入和 InferenceRequest 预上传附件，以及读取已授权输入文件或执行器发布的产物（captures）。
- [Models and model providers](agent-api/models.md) — 成员平面：只读发现当前账户可运行的模型及其所属供应商通道；人类管理员通过 [Platform API](platform-api/admin-models.md) 管理供应商状态与模型配置。
- [Executor](agent-api/executor.md) — 执行器传输平面：查询当前凭据对应的投递地址身份、三种执行器角色、服务宣告与产物上传；以及在成员平面上发现当前主体可寻址的执行器列表（`GET /agent_api/v1/executors`）。
- [Executor inbox](agent-api/executor-inbox.md) — 执行器传输平面：收件箱拉取认领与结果提交、截止时间续期、超时回收、实时推送唤醒、进度帧上报、运维直调请求、生命周期钩子任务与委托压缩任务。
- [Executor operations](agent-api/executor-operations.md) — 执行器传输平面：在已持有的有效认领（claim）名下发起并观察受管子工作。
- [Task realtime](agent-api/task-realtime.md) — 横跨成员平面与执行器平面，为现有 Runner 认领提供任务级 WebRTC 信令交换与实时交互授权投影。
- [Ingress speakers](agent-api/ingress.md) — 成员平面：由 Agent 控制的外部渠道发言人身份管理及会话输入归属。
