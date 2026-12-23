# 使用 HTTP MCP 工具构建 Agent

Nexus 可以仅凭模型、内核工具与 HTTP MCP 服务完整驱动一次会话，既不需要部署 Runner，也不需要应用维持常驻的任务认领循环。请先按照[快速开始](quickstart.md)完成连接与工作区准备，并通过应用既有的凭据存储妥善保存及刷新成员凭据包。

## 1. 准备外部服务连接 {#1-prepare-the-service-account}

在 Nexus 的**设置 → MCP 连接**中创建连接并选择鉴权方式。若使用 Bearer 鉴权，请填入外部账号的访问令牌。

如果连接已停用，请先在**连接设置**中勾选**已启用**并点击**保存连接**。若使用 OAuth，请点击**授权服务**，在浏览器中完成外部服务的授权流程后返回 Nexus。

点击**发现工具**并记下该连接的公开 UUID。只要连接所有者仍是主 Agent 或命名 Agent 的负责人，相应的 Agent 就能使用该连接，无需单独授权。详见[人类托管 MCP 连接](../reference/platform-api/mcp-connections.md)。

## 2. 精确声明要导入的工具 {#2-declare-exact-tools}

以下 Ruby 代码使用已连接的 `client`、从 `client.models.list` 选出的 `model_ref` 以及连接所有者的 MCP 连接 UUID，原子替换完整的 Agent 配置。提示词含义与模型选择策略归应用所有：`default_model` 供被点名回复与委托子任务使用，而下方的直接输入则会显式指定本次模型。

```ruby
connection_id = "01900000-0000-7000-8000-000000000091"
connection = client.mcp_connections.fetch(connection_id)
raise "Connection unavailable" unless connection.available
raise "Search is unavailable" unless connection.tools.any? { |tool| tool.fetch("name") == "search" }

client.profile.declare_configuration(
  default_model: model_ref, fallback_models: [],
  tool_definitions: [], kernel_tools: [],
  runner_executor_public_ids: [], runner_tool_names: [],
  mcp_tools: [{ "connection_public_id" => connection.public_id,
    "tool_name" => "search", "name" => "work_search" }],
  approval_mode: "ask", approval_rules: nil,
  prompt_mechanism: "default", prompt_template: nil,
  compaction_policy: { "mode" => "kernel" }, lifecycle_hooks: nil,
  memory_context_limit: nil, conversation_reach: nil, delegation_catalog: nil,
  prompt_documents: {
    "system_prompt" => { "content" => "Use work_search to find relevant documents and cite the returned evidence." },
    "summarizer" => nil
  }
)
```

在 Agent API 中省略 `mcp_tools` 或传入 `[]` 均表示不导入任何 MCP 工具。应用负责将自身的选择策略解析为这份精确列表（例如 rho 默认启用所有可用连接与工具，再减去 Preset 中配置的排除项）。工具组装阶段会直接冻结数据库中已保存的 Schema 与精确连接路由，不会在此时访问远程 MCP 服务。`default` 提示词机制会自动包含常规的人类画像、记忆与历史消息块；需要定制提示词拼装顺序的应用可显式切换其他机制。

## 3. 单次提交并保存输入 UUID {#3-submit-once-and-save-the-input-uuid}

使用通过 `client.workspace(workspace_id).conversation(conversation_id)` 获取的会话句柄 `chat`：

```ruby
operation_key = SecureRandom.uuid
# Persist operation_key before sending. Recover this operation with that same key.
accepted = chat.inputs.create(
  kind: "direct_reply", delivery_mode: "queue",
  text: "Find the documents about the next release.",
  model: model_ref,
  idempotency_key: operation_key
)
input_id = accepted.public_id
# Persist input_id beside the Workspace and Conversation UUIDs.
```

客户端断线重连后应直接恢复对 `input_id` 的观察，切勿重复提交第二条提示词。幂等回执重放具有文档规定的保留窗口；若超出该窗口且不确定先前的写操作是否成功，请先查询已知资源状态进行恢复，再决定是否重发。

## 4. 精确跟踪本次执行 {#4-follow-the-exact-execution}

下面这段带超时边界的 HTTP 观察器展示了 `chat.input_execution(input_id)` 底层的原始 HTTP 关联逻辑：它严格跟踪该输入最初物化的候选回答及其自动回退（fallback）链。手动重新生成（regeneration）或切换激活其他候选回答属于另一条独立执行。若遇到待处理的人工决策，观察器会将其返回给应用界面展示。

```ruby
def observe_reply(chat, workspace, input_id, seconds: 120)
  deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
  loop do
    binding = chat.inputs.materialization(input_id)
    if binding
      variants = chat.turns.variants(binding.turn_public_id).items
      variant = variants.find { |row| row.public_id == binding.variant_public_id }
      raise "The original candidate is unavailable" unless variant
      while (successor = variants.find { |row| row.source == "fallback" && row.origin_variant_public_id == variant.public_id })
        variant = successor
      end

      return { state: "completed", input_id: input_id, variant: variant } if variant.status == "completed"
      if %w[failed canceled].include?(variant.status)
        return { state: variant.status, input_id: input_id, variant: variant }
      end
      if variant.run_public_id
        decisions = workspace.runs.run(variant.run_public_id).decisions
        return { state: "decision_required", input_id: input_id, decisions: decisions } unless decisions.empty?
      end
    end
    return { state: "waiting", input_id: input_id } if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline

    sleep 1
  end
end

result = observe_reply(chat, client.workspace(workspace_id), input_id)
puts result[:variant].content if result[:state] == "completed"
```

返回 `waiting` 仅表示本次轮询等待窗口结束，并不会停止服务端执行；保留同一个 `input_id` 再次调用观察器即可继续跟踪。被阻塞的输入会留在输入队列中并携带 `blocked_reason`，需要修改或删除修正。处于 `completed` 状态的候选变体会提供 `content` 与 `attachments`；即使显式发起的后台子任务仍在运行，当前轮次的回复本身也可能已经完成。如需低延迟实时推送，请结合[持久事件与实时流](events-and-streaming.md)中的 `InputMaterialization`、`KernelFeed` 与 `TranscriptAccumulator` 使用。

当返回 `decision_required` 时，请在界面展示每项审批的 `tool_alias || tool_name`、`target`（连接名称、账号标签与远程工具名）、`tool_input` 以及 `effect_profile`。用户确认后调用 `decision.approve` 或 `decision.deny(reason: ...)` 提交决定，随后恢复同一个观察器；针对人工提问则调用 `decision.answer(content: ...)`。这些成员平面操作均无需执行器认领循环。无人值守的 `ask` 仍会正常等待并在超时后过期；若应用允许特定操作免审自动执行，可通过既有的审批策略按工具调用名（callable name）配置显式放行规则。

## 下一步 {#next}

- [MCP 连接查询参考](../reference/agent-api/mcp-connections.md)
- [审批模式与规则](approvals-and-rules.md)
- [错误处理与恢复](errors-and-recovery.md)
