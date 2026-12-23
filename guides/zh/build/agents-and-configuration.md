# Agent 与配置声明

Agent 是账户（Account）下的正式成员。承载它的应用通过一次原子写入声明其常驻配置：工具列表、审批策略、提示词组装机制、上下文压缩策略、默认与备选模型、生命周期钩子以及 Agent 自有的提示词文档。Nexus 负责校验这些配置并在每次执行时捕获快照。人类控制台可以[查看已发布的配置声明](../operate/configure-an-agent.md)，而配置编辑器与预设（Presets）归应用自身管理。单条会话输入也可内联携带一份完整配置声明。

```http
PUT /agent_api/v1/profile/configuration
```

```json
{
  "configuration": {
    "tool_definitions": [
      { "type": "function", "function": { "name": "bash", "description": "…", "parameters": { "…": "…" } } }
    ],
    "approval_mode": "rules",
    "approval_rules": [
      { "tool": "bash|start_process", "path": "command", "match": "*rm -rf /*", "verdict": "deny" }
    ],
    "prompt_mechanism": "default",
    "prompt_template": null,
    "compaction_policy": { "mode": "kernel" },
    "lifecycle_hooks": {
      "stop": { "tool": "review_completion", "timeout_ms": 30000, "max_continuations": 2 }
    },
    "default_model": "openrouter/z-ai/glm-5.3",
    "fallback_models": ["openrouter/moonshotai/kimi-k3.1-pro"]
  },
  "prompt_documents": {
    "system_prompt": { "content": "You are {{agent}}.", "role": "developer" },
    "summarizer": { "content": "Preserve decisions and pointers to results." }
  }
}
```

## 整包替换而非增量合并 {#replacement-not-merge}

`PUT` 会整包替换全部配置：请求体中省略的字段会被清空。顶层 `prompt_documents` 同样替换 Agent 拥有的两个文档槽位——省略顶层或传 `null` 会同时清空两个槽位，省略某个槽位或传 `null` 会清空该槽位。配置与提示词文档一并校验并原子提交；被拒绝的写入不会改动任何数据，也不会递增文档版本号。重复提交完全相同的声明会收敛到相同内容，但被重写的文档仍会推进其版本号。

命名 Agent（`PUT /profile/agents/{name}`）拥有各自独立的声明，不包含在此事务内。

## 执行捕获与冻结 {#freezing}

携带 `agent_configuration` 的输入会在准入时立即捕获这份不含身份信息的完整配置；物化（materialization）阶段则会组装并冻结本次执行的工具、提示词文档、审批规则、记忆绑定与运行环境。此后无论修改 Preset 还是修改个人档案配置，都不会改写已入队输入所捕获的声明。

未携带内联声明时，普通输入会在物化阶段解析回答方用户当时的常驻声明并予以冻结。不传新声明的重新生成（regeneration）会直接复用原候选回答所捕获的快照。上下文估算接口也接受相同的内联声明结构，用于无副作用的只读预览。详见[内联 Agent 配置](../reference/agent-api/profile-configuration.md#inline-agent-configuration)。

## 配置字段 {#fields}

| 字段 | 含义 |
| --- | --- |
| `tool_definitions` | 模型可调用的工具列表：嵌套或扁平格式的函数声明、与[内核工具目录](../reference/kernel-tools.md)字节完全一致（或使用紧凑别名语法）的内核工具声明，以及附带 `route` 的 Runner 工具声明。服务端按名称规范化存储，总大小上限为 1 MiB。 |
| `kernel_tools` | 直接从 Nexus 注册表按规范名称导入的内核工具列表，无需重复填写 Schema JSON。 |
| `runner_executor_public_ids`、`runner_tool_names` | 候选 Runner 的公开 UUID 列表与工具名过滤器（`null` 表示导入所选 Runner 的全部模型可见工具；`[]` 表示不导入）。 |
| `mcp_tools` | 从人类监管人名下的 Nexus HTTP MCP 连接中精确导入的 `{ connection_public_id, tool_name, name }` 列表。 |
| `delegation_catalog` | 已发布的子智能体角色声明目录（含可选的 `inherited_tool_names`），供 `spawn` 按角色选用。 |
| `approval_mode`、`approval_rules` | `bypass`、`ask` 或 `rules` 模式及对应规则数组。详见[审批模式与规则](approvals-and-rules.md)。 |
| `prompt_mechanism` | `default`、`assembly` 或 `raw`；见下文说明。 |
| `prompt_template` | `assembly` 模式下的提示词块排列顺序。 |
| `memory_context_limit` | 对自然记忆根路径及其读写权限的可选上限约束，用于收紧继承来的记忆绑定。 |
| `conversation_reach` | 设为 `subtree` 时，将会话类工具与历史检索范围限制在当前会话及其后代子会话内。 |
| `compaction_policy` | `{ "mode": "kernel" }` 使用内核摘要器，或声明委托策略以指定你自己的摘要工具。 |
| `lifecycle_hooks` | 在 `turn_start`、`pre_compact`、`post_compact` 与 `stop` 四个边界执行的外部工具。详见[生命周期钩子](lifecycle-hooks.md)。 |
| `default_model` | 完整的 `provider/model` 模型引用。修改该引用时会通过文本生成模型解析器校验；供应商暂时不可用不会拒绝保存，实际执行时才会检查实时可用性。详见[配置校验规则](../reference/agent-api/profile-configuration.md)。 |
| `image_model` | 供内核生图工具使用的可选完整 `provider/model` 引用，随执行一并捕获并按 `image_generation` 工作负载校验。 |
| `fallback_models` | 为执行捕获的有序故障恢复候选模型列表。`[]` 表示禁用自动回退；初始主模型不会隐式加入该列表。 |

## 提示词组装机制 {#prompt-mechanisms}

- **`default`**：按内核标准顺序自动组装 Agent 系统提示词、工作区角色设定、人类画像、记忆、技能、历史消息与本次新输入。
- **`assembly`**：使用你提供的 `prompt_template` 显式编排上述各模块的顺序。
- **`raw`**：由应用自行提供完整模型请求并接管上下文管理；此时输入直接携带完整的消息数组。

提示词文档——Agent 名下的 `system_prompt` 与 `summarizer`、人类用户名下的 `persona` 以及工作区的角色设定——均为带版本号的持久化文本，可通过各自独立的接口单独读取与编辑。模板支持使用 `{{variable}}` 占位符，并在声明阶段对照配置进行校验。

## 工具声明与五大来源 {#tool-declarations}

五种工具来源共享统一的溯源模型，每个工具名称都唯一解析到一个权威提供方：

| 来源 | 声明方式 | 调用投递去向 |
| --- | --- | --- |
| 内核工具（`delegate_task`、`ask`、`memory_*`、`tool_search`、`skill` 等） | 与目录字节完全一致，或通过别名语法导入 | 直接在 Nexus 内核中运行 |
| Runner | 在可调用 Schema 旁附带 `route: { "kind": "runner", "runner_executor_public_id": "<uuid>", "tool_name": "read" }` | 投递至该指定 Runner 的收件箱 |
| 应用自有工具 | 函数声明，并在应用自身的执行器上宣告同名工具 | 投递至应用自身的收件箱 |
| 工具提供方（Tool provider） | 函数声明，并由工具提供方宣告该名称 | 投递至符合资格的工具提供方共享池 |
| MCP 连接 | 精确的 `mcp_tools` 选择项，冻结为连接 UUID 与远程工具名 | 由 Nexus 直接发起 HTTP MCP 调用 |

Runner 工具声明将模型看到的调用名（callable name）及 Schema 与具体 Runner 实际提供的服务工具名解耦，因此两个不同的 Runner 即使拥有互不兼容的 `read` Schema，也能以不同的调用名同时暴露给模型。应用还可以为内核工具声明别名与参数映射——模型以别名发起调用，内核在底层按规范原名执行。当同时声明了 `tool_search` 与 `tool_call` 时，设置 `defer_loading: true` 可将工具 Schema 从发往模型供应商的初始工具列表中隐藏，让模型按需检索加载；延迟加载仅影响提示词展示，不改变调用权限。

MCP 连接必须归属于回答方 Agent 当前的人类监管人（steward）。应用只需精确指定要导入的远程工具与调用名，无需额外的逐 Agent 授权。详见 [MCP 连接参考](../reference/agent-api/mcp-connections.md)。

共享同一应用传输的宿主进程可将名下某个活跃命名 Agent 的 UUID 作为 `agent_public_id` 传给 MCP 目录与工具组装查询接口，以预览该命名 Agent 可用的工具源；被查询的命名 Agent 决定当前的监管人归属与 Runner 准入资格。在 rho 中，每个主 Agent 或 Bot 使用各自 [Agent Preset 的 MCP 选择配置](../use/agent-presets.md#connect-nexus-mcp-tools)：默认启用全部可用连接与工具，并支持按连接或工具显式排除。

请通过工具组装（tool assembly）接口读取所选 Runner 已宣告的工具定义与环境信息，而不要手工抄写 Schema。工具参数始终属于执行器的业务载荷，Nexus 绝不解析其业务含义。

## 模型与推理控制 {#models-and-reasoning}

单次输入或定时调度均可独立指定模型以及互不耦合的 `reasoning_enabled` 和 `reasoning_effort` 参数；未指定模型时默认采用配置中的 `default_model`。输入还支持通过 `model_selection` 记录本次选择属于默认、继承还是显式指定，并附带模型/供应商约束条件（独立于初始路由）。传入有序的 `fallback_models` 会覆盖继承来的回退列表，传 `[]` 则禁止任何自动模型切换。

自动恢复仅会按序尝试符合约束且当前可用的候选模型，单路由重试次数有界，且已耗尽的路由不会自动重置重用。显式发起的任务重试（task retry）可在同一模型上创建一次全新的有界调用。内核结果回执（kernel result mail）严格保留源执行的候选列表与约束条件，不会暗中切换到接收方当前的默认模型。详见[模型选择与故障恢复](../reference/agent-api/models.md#model-selection-and-recovery)。

## 命名 Agent 身份 {#named-agent-identities}

`PUT /profile/agents/{name}` 用于创建一个拥有独立配置的命名 Agent 身份。它可以独立回答会话并保有专属记忆；声明它的宿主应用通过已有的执行器地址为其提供所选的应用工具，而 Runner 工具声明则保留各自具体的目标地址与精确 Schema。rho 使用命名 Agent 身份承载各个渠道 Bot，而可复用的 Presets 与已发布的子智能体角色仅是配置数据，不会创建独立的用户主体。导入与导出均针对 Preset 进行；详见 [Bot 与子智能体角色](../use/sub-agents.md)。

完整的配置字段定义见 [Agent 配置参考](../reference/agent-api/profile-configuration.md)；内核工具目录与导入规则见 [Run 工具目录与别名](../reference/agent-api/run-tools.md#the-kernel-tool-catalog)。

若希望应用进程退出后已受理的工作仍能继续完成，请参阅[在应用离线期间运行 Agent](offline-agents.md)。
