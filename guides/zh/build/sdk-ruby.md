# Ruby SDK

Ruby gem（`cybros_agent`，要求 Ruby `>= 4.0`，唯一运行时依赖为 `httpx`）在 `CybrosAgent::` 命名空间下提供强类型的 API 资源、OAuth 授权、凭据管理、任务编排以及可选的实时流客户端。请直接从仓库路径引入：

```ruby
gem "cybros_agent", path: "sdks/ruby"
```

跨语言共享契约与兼容性策略详见[官方 SDK 总览](sdks.md)。

| 模块 / 类 | 提供的能力 |
| --- | --- |
| `CybrosAgent::DeviceFlow::Client` | 设备码授权申请、遵循服务端间隔与截止时间的轮询、刷新轮换与吊销 |
| `CybrosAgent::ApplicationOAuth::Client` | 面向浏览器应用的 Authorization Code + PKCE 与设备码登录，返回人类平台凭据及可选的 Agent 或独立机器凭据包 |
| `CybrosAgent::Credentials::OAuth` | 基于应用提供的存储端口管理凭据谱系，内置防信号中断的原子轮换保护 |
| `CybrosAgent::Credentials::APIKey` | 在同一应用存储端口下管理各平面的长期静态 API 密钥（无刷新逻辑） |
| `CybrosAgent::Client` | 成员平面：profile、提示词文档、记忆与键值存储、工作区及其管理命令、会话、输入、轮次、上传、定时任务、Run 及其待处理决策、`InferenceRequest`、模型发现与执行器列表 |
| `CybrosAgent::ExecutorClient` | 执行器传输平面：服务宣告（announcement）、收件箱查询、认领、续期、提交结果、产物捕获与进度上报 |
| `CybrosAgent::PlatformClient` | 人类个人设置与系统管理接口，供 `cmctl` 及 rho 的设置代理使用 |
| `CybrosAgent::Platform::Sessions` | 人类密码登录（`create`）与浏览器设备码登录（`create_with_device`），返回 Platform API 会话凭据 |
| 持久化事件流、`InputMaterialization`、`InputExecution` | HTTP 重放与 Action Cable 归并协调、已受理输入关联，以及对该执行状态、正文内容与待处理决策的精确恢复 |
| `CybrosAgent::Steps` | 客户端编排 DAG 步骤的类型化构建器 |
| `CybrosAgent::Toolsets` | 供 `kernel_tools:` 使用的 8 个内核工具组——`orchestration`、`conversation`、`history`、`memory`、`discovery`、`skills`、`images`、`schedules`——并支持对照当前部署目录执行显式 `verify` 校验 |
| Realtime | 运行在 `async` 反应器内的可选 Action Cable 模块；使用方需自行引入 `async-websocket` |

SDK 只负责协议而不接管存储：不主动创建或读写任何文件、目录或日志。应用自行实现凭据存储端口及所需的业务状态持久化。同步 HTTP 客户端可完全独立于实时流依赖栈单独加载。

三类客户端均支持传入静态 `credential:`，或传入每次请求前读取一次的可调用对象 `credential_provider:`，使长生命周期的上下文在 OAuth 令牌轮换后依然无缝工作。所有支持幂等的创建接口都要求调用方显式传入自行生成的 `idempotency_key:`，SDK 绝不会暗中代为生成。类型化异常（`CybrosAgent::Api::Error` 及其子类）完整保留错误信封中的 `code` 与 `details`。

rho 即是完全构建在该 SDK 之上的官方参考应用。

`conversation.export(io)` 会将[会话诊断导出包](../reference/agent-api/conversation-export.md)流式写入调用方传入的 IO 对象并返回 HTTP 响应；调用方负责自行关闭 IO，并在下载中途失败时丢弃不完整的局部输出。

## API 密钥 {#api-keys}

对于仅调用 Agent API 的应用，可直接使用静态成员密钥初始化客户端：

```ruby
client = CybrosAgent::Client.new(
  base_url: "https://nexus.example",
  credential: ENV.fetch("CYBROS_API_KEY")
)
profile = client.profile.fetch
```

拥有自有凭据存储的应用可通过 `Credentials::APIKey.issue(authority:, store:, access_token:, executor_access_token:)` 安装静态密钥（纯独立 Runner 存储只需传入 `executor_access_token:`）。`Credentials.load(authority:, store:)` 会根据文档记录的 `authentication_kind`（`oauth` 或 `api_key`）自动加载对应持有器：两者暴露完全一致的分平面凭据读取方法与 `revoke` 接口，仅 OAuth 的 `refreshable?` 为真。静态 API 密钥没有过期时间、轮换计数或 refresh token，遇到 `401` 时直接按对应被拒平面报错而不会尝试刷新。调用 `revoke` 时会依次对所持有的每枚密钥调用 OAuth 吊销端点，仅在全部成功后才清空本地存储；若中途中断或失败，可安全重试。

创建 Agent 的接口见[个人 Agent 管理 API](../reference/platform-api/agents.md)；人类监管人签发与吊销密钥的流程见 [Agent API 密钥参考](../reference/platform-api/agent-api-keys.md)。

## 执行观察与恢复 {#execution-observation}

Ruby 的 `wait_for_tool_result` 负责托管单任务请求型 Run 的完整收尾：当目标任务以非 `completed` 终态结束，或超出调用方设定的 `patience` 等待期限时，它会自动停止该 Run 并返回终态 Task；而中断等待器本身仅关闭本地观察。这一托管清理行为不同于 TypeScript 与 Rust 中仅做纯观察的工具结果等待器（后者将 Run 生命周期控制权完全留给应用）。

提交会话输入前请先记录当前的事件流位点（position），随后将该位点与受理返回的 Input UUID 一并保存，即可精确跟踪该条输入，而绝不会误把后续新输入的回答张冠李戴：

```ruby
observation = conversation.input_execution(input_public_id, position: saved_position)
observation.refresh

if observation.result
  snapshot = observation.recover
  decisions = observation.decisions if snapshot.attention
end
```

`refresh` 仅通过事件重放与必要的补偿读取来追踪该输入的物化（materialization）映射，不会拉取候选变体列表、Run 详情或待处理决策详情。物化后的 `result` 保存原始的 turn、variant 与 Run 标识；物化完成前的排队阻塞原因与上下文压缩进展则通过 `blocked_reason` 与 `compaction` 暴露。等待循环、超时截止与位点持久化均由应用自身掌控。

`recover` 会显式读取目标候选变体、保留期内的事件以及当前 Run 状态。`snapshot.execution` 严格且仅沿着原始候选回答的自动回退（fallback）链追踪，手动重新生成或后续新输入均无法顶替它；当候选变体可读时，`snapshot.content` 即为其保存的正文。由于底层读取由数次独立查询组成，在内核状态尚未完全收敛的瞬间可能需要稍后再次读取。对于已知物化标识但手头没有输入回执的执行，可直接传入 `InputMaterialization::Result` 调用 `conversation.execution(result)`。

`snapshot.terminal?` 描述的是当前所观察这轮回复本身是否结束，而非其关联 Run 内所有后台衍生工作是否全部结束——已完成的回复完全可以与仍在后台运行的 Run 并存。`snapshot.attention` 描述当前需要介入的事项（包括运行中 Run 上的追问与待审批项），仅在显式调用 `decisions` 时才会拉取各项决策的完整载荷。`snapshot.needs_attention?` 的含义与 `Run#needs_attention?` 完全一致，仅当 Run 本身的状态为 `needs_attention` 时返回真，不能用它来判断是否存有任意待处理的人工决策。作答、批准、重试与停止均由应用显式调用；结束本地观察不会停止服务端执行。详见[持久事件与实时流](events-and-streaming.md)。

## 工作区消息策略 {#workspace-messaging}

工作区所有者（Workspace owner）可使用其成员客户端读取并整包替换工作区内的 [Agent 消息互通策略](../reference/agent-api/workspaces.md#read-messaging)：

```ruby
workspace = owner_client.workspace(workspace_public_id)
policy = workspace.messaging
workspace.set_messaging(
  agents: [
    {
      "agent_public_id" => recipient_public_id,
      "mode" => "private",
      "allowed_sender_public_ids" => [sender_public_id]
    }
  ],
  lock_version: policy.lock_version
)
```

读取与写入均返回 `WorkspaceMessaging`，其 `agents` 数组包含每名接收方 Agent 的 `AgentMessaging` 配置：`public` 接受任何其他符合条件 Agent 的联系；`private` 仅接受已保存白名单内的发送方及其自身。切回 `public` 时会保留已保存的发送方列表而不将其用于准入拦截。写入操作采用整包替换，未列出的 Agent 一律恢复为默认的 `public`；传入 `agents: []` 可清空所有自定义模式与发送方列表。若工作区版本号过期，将抛出错误码为 `stale_object` 的 `CybrosAgent::Api::Conflict` 异常，请重新读取最新策略合并后再提交。
