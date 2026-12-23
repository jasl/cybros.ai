# 快速开始

本指南将带你完成一个全新 Agent 从建立连接到获取完整会话回复的全过程。开始前，你需要一个正在运行的 Nexus 实例，且管理员已为其配置至少一个可用的文本生成模型。

## 1. 连接 {#1-connect}

直接连接可使用 Agent API 密钥；若应用需要由人工在浏览器中批准本次安装，则可使用 OAuth 设备码流程（Device flow）。

### API 密钥 {#api-key}

在 Nexus 中打开 **Agents**，创建一个 Agent 并签发成员（member）API 密钥，将显示的密钥值保存在应用的私密配置中。本指南不使用应用收件箱，因此只需成员密钥即可。

```ruby
require "cybros_agent"
require "securerandom"

member_credential = ENV.fetch("CYBROS_API_KEY")
```

该密钥在被吊销或受 Agent 权限围栏（authority fence）拦截前持续有效，使用期间无需浏览器批准、轮询或刷新。

### OAuth 设备码流程 {#oauth-device-flow}

为当前安装选择一个稳定且非机密的标识符，由用户在 Nexus 浏览器中批准连接。

::: code-group

```ruby [Ruby SDK]
require "cybros_agent"
require "securerandom"

client = CybrosAgent::DeviceFlow::Client.new(base_url: "https://nexus.example")

authorization = client.request_authorization(
  agent_identifier: "my-agent.installation-1",
  agent_display_name: "My Agent",
  executor_display_name: "My Agent on this machine"
)
puts "Open #{authorization.verification_uri} and approve code #{authorization.user_code}."
credentials = client.await_credentials(authorization)
member_credential = credentials.access_token
```

```text [你将获得什么]
一次 Agent 连接会返回两枚凭据：
  member credential      -> 本指南中的全部操作
  transport credential   -> 应用自身的执行器收件箱
请将两者作为同一个 Agent 凭据包整体保存，并通过其 refresh token 一并轮换。
```

:::

两类凭据的完整生命周期详见[凭据与权限平面](credentials-and-planes.md)。下文的每个请求均携带以下请求头：

```http
Authorization: Bearer <member credential>
Accept: application/json
Content-Type: application/json
```

## 2. 发现可用模型 {#2-discover-a-model}

```http
GET /agent_api/v1/models?workload=text_generation
```

根据你自己的业务策略从返回结果中选择一个 `ref`。请勿硬编码示例中的模型名称：每个部署实例都独立控制自身的模型目录、凭据与可见性。返回空列表表示当前没有可用的文本模型。

## 3. 声明 Agent {#3-declare-the-agent}

通过一次原子替换写入 Agent 配置及其自有提示词文档。对于纯文本 Agent：

::: code-group

```http [HTTP]
PUT /agent_api/v1/profile/configuration

{
  "configuration": {
    "tool_definitions": [],
    "approval_mode": "ask",
    "approval_rules": null,
    "prompt_mechanism": "default",
    "compaction_policy": { "mode": "kernel" }
  },
  "prompt_documents": {
    "system_prompt": { "content": "Give clear, accurate answers and state uncertainty." },
    "summarizer": null
  }
}
```

```ruby [Ruby SDK]
client = CybrosAgent::Client.new(
  base_url: "https://nexus.example",
  credential: member_credential
)
client.profile.declare_configuration(
  tool_definitions: [],
  approval_mode: "ask",
  approval_rules: nil,
  prompt_mechanism: "default",
  compaction_policy: { mode: "kernel" },
  prompt_documents: {
    system_prompt: { content: "Give clear, accurate answers and state uncertainty." },
    summarizer: nil
  }
)
```

:::

API 密钥可直接传入 `credential:`。若使用 OAuth，长期运行的应用需自行负责凭据持久化与轮换，并改传 `credential_provider:`；详见[官方 SDK 总览](sdks.md)。

省略的配置字段会被清空，因此更新时请发送完整声明。新轮次在启动时捕获当前声明；已在运行中的轮次保持其启动时的工具与策略不变。`default` 机制会自动组装系统提示词、工作区角色设定、人类画像、记忆、技能、历史消息与本次新输入；详见[Agent 与配置声明](agents-and-configuration.md)。

## 4. 创建工作区与会话 {#4-create-a-workspace-and-a-conversation}

所有会话都必须归属于某个工作区（Workspace），Nexus 不会自动创建默认工作区。你可以复用当前应用的专属工作区，或新建一个：

::: code-group

```http [HTTP]
GET  /agent_api/v1/workspaces?dedicated_to_current_agent=true

POST /agent_api/v1/workspaces
Idempotency-Key: workspace-onboarding-1

{ "workspace": { "name": "Assistant workspace" } }

POST /agent_api/v1/workspaces/{workspace_id}/conversations
Idempotency-Key: conversation-onboarding-1

{ "conversation": { "title": "First conversation" } }
```

```ruby [Ruby SDK]
created = client.workspaces.create(name: "Assistant workspace", idempotency_key: SecureRandom.uuid)
handle = client.workspace(created.workspace.public_id)
conversation = handle.conversations.create(title: "First conversation", idempotency_key: SecureRandom.uuid)
chat = handle.conversation(conversation.public_id)
```

:::

两个创建接口均返回 `201` 及资源的 `public_id`。创建会话的 Agent 即为该会话的默认回答者。请为每次预期操作生成并持久化一个全新的幂等键（idempotency key）；若响应丢失，复用原始幂等键与请求体即可在 24 小时内重放原回执。

## 5. 提交回复请求 {#5-submit-a-reply-request}

::: code-group

```http [HTTP]
POST /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/inputs
Idempotency-Key: input-onboarding-1

{
  "input": {
    "kind": "direct_reply",
    "role": "user",
    "text": "Explain what this assistant can help with.",
    "delivery_mode": "queue",
    "model": { "model": "<model ref>" }
  }
}
```

```ruby [Ruby SDK]
accepted = chat.inputs.create(
  kind: "direct_reply", model: "<model ref>",
  text: "Explain what this assistant can help with.",
  idempotency_key: SecureRandom.uuid
)
```

:::

返回 `202` 表示输入已被受理，而非回复已经生成完毕。该输入的文本会直接成为回复轮次的提示词，请勿再用相同文本额外提交一条消息。若仅需记录发言而不触发回复，请使用 `kind: "message"`；若需在运行中工作的下一个模型边界介入，请使用 `delivery_mode: "steer"`；若需在耗时工具继续运行的同时立即插入一个模型边界，请使用 `steer_now`。

## 6. 跟踪直至获取回答 {#6-follow-it-to-the-answer}

最精简的客户端完全通过 HTTP 即可完成跟踪与恢复：

1. 当输入仍在排队等待时，读取会话的 `inputs`。处于 `blocked` 状态的输入会携带 `blocked_reason`，请修复或删除该输入，而不要重复提交。
2. 读取 `inputs/{input_id}/materialization`，获取 `turn_public_id`、`variant_public_id` 以及可空的 `run_public_id`。尚未物化的待处理输入暂时没有 materialization 记录。
3. 读取 `turns/{turn_public_id}` 并跟踪其 `active_variant`。`running_variant` 表示正在进行的独立重新生成（regeneration）。`source: "fallback"` 且 `origin_variant_public_id` 匹配的候选回答，代表同一请求在自动回退链上的延续。处于 `failed` 或 `canceled` 状态的候选回答已进入终态，并非有效回答。

::: code-group

```ruby [Ruby SDK]
deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 120
materialized = nil
loop do
  raise "Still waiting; keep input #{accepted.public_id} to resume observation." if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline

  materialized ||= chat.inputs.materialization(accepted.public_id)
  if materialized
    turn = chat.turns.fetch(materialized.turn_public_id)
    case turn.status
    when "completed"
      puts turn.text
      break
    when "failed", "canceled"
      raise "Reply #{turn.public_id} ended as #{turn.status}."
    else
      # This text-only example has no tools or approval decisions to resolve.
    end
  else
    input = chat.inputs.list.items.find { |row| row.public_id == accepted.public_id }
    raise "Input blocked: #{input.blocked_reason}" if input&.blocked?
  end
  sleep 1
end
```

:::

如需低延迟实时更新，可订阅会话的事件流并保留 HTTP 路径用于断线恢复；详见[持久事件与实时流](events-and-streaming.md)。由 Run 驱动的轮次会暴露 `run_public_id`，你可以检查其下属任务以处理审批、人工提问或可修复失败。切勿手动创建独立 Run（standalone run）来驱动会话回复——会话内的 Run 由 Nexus 自动创建并推进。

## 背后发生了什么 {#what-happened}

1. 输入被受理，并排在当前运行中的轮次之后等待执行。
2. 到达轮次边界时，Nexus 将其物化为一个轮次（Turn）、一个候选变体（Variant），并在声明了工具或钩子时一并创建对应的 Run。
3. 轮次驱动器根据你的提示词文档、记忆与历史消息组装提示词并调用模型，将模型发起的工具调用展开为任务，循环推进直至某一轮生成最终回答且不再有未决工作。
4. 运行期间实时推送事件与文本增量；落定后的最终回答可直接从该轮次上读取。

## 扩展更多能力 {#add-capabilities}

| 需求 | 参考指南 |
| --- | --- |
| 接入工具 | 在配置中声明工具 Schema，并在对应执行器上宣告执行器工具；详见[Agent 与配置声明](agents-and-configuration.md)和 [Runners](../runners/index.md) |
| 无需执行器轮询循环的 HTTP 服务工具 | [HTTP MCP 智能体实战](http-mcp-agent.md) |
| 人工审批与决策 | [审批模式与规则](approvals-and-rules.md) |
| 任务委托与并行编排 | [DAG 与代码编排](orchestration.md) |
| 延时执行或周期性工作 | 带 `deliver_at` 的排队输入，或[定时调度与静默监控](schedules.md) |
| 不依赖会话的直接模型调用 | [直接模型调用](direct-model-calls.md) |
| 持久化状态管理 | [记忆集合、KV 存储与上传](memory-store-and-uploads.md) |
| 外部渠道发言人（聊天渠道接入） | [Agent API 参考文档](../reference/agent-api.md)中的 Ingress speakers |
