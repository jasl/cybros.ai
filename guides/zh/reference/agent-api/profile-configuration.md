---
title: "Agent 配置声明"
description: "Agent 常驻配置的唯一写入入口：工具定义、内核导入、Runner 候选、模型路由、别名、审批规则与生命周期钩子。"
---

# Agent 配置声明（Agent configuration）

这是 Agent 的常驻声明（standing declaration）：规定模型可以调用哪些工具、工具在哪里运行、由哪些模型作答，以及每一轮调用如何穿过内核审批阶段。未附带内联配置的回复会在轮次实例化（materialization）时读取这份常驻声明，并将其冻结到当次执行上；或者，输入也可以在准入时直接捕获一份不带身份的内联声明（见下文）。应用自主掌控其常驻声明与提示词文档；Nexus 负责校验并为每次执行拍下通用快照，而人类平台端仅提供只读检视投影。

```http
PUT /agent_api/v1/profile/configuration
```

Agent 在单个数据库事务内全量替换其 `configuration` 块以及自身的 `system_prompt` 和 `summarizer` 两篇文档。Nexus 会将显式工具声明、选定的普通内核工具、所选 Runner 已宣告的模型工具 Schema 以及显式挑选的 MCP 工具合并组装为最终受理的工具集。

## 请求体 {#body}

```json
{
  "configuration": {
    "tool_definitions": [
      { "type": "function", "function": { "name": "bash", "description": "…", "parameters": { "type": "object", "properties": { "command": { "type": "string" } }, "required": ["command"] } } }
    ],
    "approval_mode": "bypass",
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

`PUT` 执行的是**全量替换**而非增量合并：工具列表位于每次请求缓存前缀的最前端，合并出来的不同集合意味着完全不同的缓存前缀。请求体中省略的配置字段会被清空；空的 `tool_definitions` 数组表示不声明任何显式工具，而各导入字段彼此独立。顶层 `configuration` 根对象为必填项，其内部各字段均为可选。并列的 `prompt_documents` 根对象用于替换该 Agent 持有的两个专属文档槽位：省略该根对象、传 `null` 或传空对象 `{}` 均会同时清空两个槽位；省略单个槽位或将其设为 `null` 则清空该槽位。非空槽位采用现有的提示词文档结构 `{content, role?}`：空字符串 `content` 会保存为空文档；省略 `role` 默认使用 `system`，且 `summarizer` 纯载正文内容，仅允许 `system` 角色。

### 入口直接拒绝的结构形态 {#shapes-the-door-refuses}

`configuration` 根字段必须是 JSON 对象；非空的 `prompt_documents` 根字段及非空槽位值也必须是 JSON 对象。传入其他类型会直接返回 `400 parameter_missing`，且不改动现有声明。传入空槽位对象 `{}` 则会进入常规的缺少 `content` 校验拒绝。未知槽位名与未知字段按通用参数契约忽略。

配置块、两篇文档及其校验共同构成一次原子写入：模板中的自定义变量名与替换后的 `system_prompt` 会一并联合校验，因此重命名模板变量时可以一次性平滑完成，无需经历中间非法状态。一旦配置或任一文档校验不通过，整次请求不做任何写入（文档版本号亦保持不变）。替换成功时，系统通过与单槽位编辑相同的底层写入器保留文档行并递增其 `version`。整包 `PUT` 与单槽位独立写入在同一 Agent 锁上串行化；此后的单槽位编辑将基于当时最新的模板校验。重复提交完全相同的声明会收敛到相同内容，但重写文档仍会递增其版本号——这不是基于存储响应的幂等回执重放。

现有的[提示词文档端点](profile-prompt-documents.md)依然支持单独读取与编辑各个槽位。本接口返回的完整 Agent 档案包含更新后的 `configuration`，而文档正文仍通过提示词文档读取入口查看。命名 Agent 使用各自独立的 `PUT /profile/agents/{name}` 命令，不包含在本次事务内。

`tool_definitions` 与 `compaction_policy` 按各自声明的 JSON 语法由模型层校验：工具列表为声明对象数组（空数组表示不声明），规范化 JSON 总大小受 1 MiB `tool_definitions_bound` 约束，并遵循与任务级 `tools` 相同的内核名称规则——现行内核工具要么原封不动使用[内核工具目录](run-tools.md)发布的精确 Schema 字节，要么使用紧凑别名语法声明。列表按工具名称规范化排序存储。该 1 MiB 上限覆盖来自多个权限源或多台 Runner 的工具总和；单步完整载荷与冻结执行上下文各自的 1 MiB 上限依然同时生效。`compaction_policy` 与任务级 `compaction` 结构完全一致，受 64 KiB `envelope_bound` 约束。

`default_model` 指定单个完整的 `provider/model` 引用，绝非动态路由策略。当该引用发生变化时，会交由模型解析器按 `text_generation` 工作负载校验：除下文列出的临时不可用情形外，任何解析拒绝（包括未知供应商、未知模型或不支持该工作负载）均会在该字段上返回 `422 validation_failed`；传入模型选择器（`model_selector:…`）或裸模型名会报告 `unknown_model`。未发生变化的模型引用直接保留，不重复执行解析校验。`image_model` 按相同规则针对 `image_generation` 工作负载校验。

配置声明允许保留或写入暂时不可用的模型引用：`provider_disabled`、`model_hidden`、`missing_credential`、`reauthorization_required` 与 `credential_unusable` 均**不会**阻止保存配置。真正启动执行时才会检查实时可用性并按已捕获的恢复候选链推进；成功保存配置并不代表该模型此刻一定能立即运行（且解析器在遇到临时不可用条件时可能提前结束检查，不再继续深究其余模型细节）。

### 函数工具声明 {#function-declarations}

函数声明同时支持嵌套形式 `{type: "function", function: {...}}` 与扁平形式 `{type: "function", name, description, parameters}`，两者语义完全等价。省略 `strict` 时在发往模型供应商的请求中默认为 `false`，使未列入 `required` 的属性保持可选；显式指定 `strict: true` 或 `false` 会原样保留（开启严格模式时 Schema 必须满足目标供应商的严格模式规范）。这一传输层默认值不会改写落库声明或其参数 Schema。发往供应商前会自动剥离别名解析元数据，非函数类工具则保留各自的协议字段。

每条工具声明还可添加顶层布尔注解 `defer_loading: true` 或 `false`（省略表示即时暴露）。该注解随完整 Schema 一并存储，并在序列化发往供应商前剥离。当本次执行冻结的工具集合中同时包含即时暴露的 `nexus.tools.search` 与 `nexus.tools.call`（无论原名还是别名）时，标记为延迟加载的 Schema 会从发给供应商的初始工具列表中省略：模型先通过 `tool_search` 按需检索其精确 Schema，再通过 `tool_call` 或应用侧代码编排桥调用该可调用名称。这是 Nexus 提供的跨供应商通用机制，而非特定供应商私有的 `defer_loading` 协议字段；冻结的已授权工具集、参数 Schema 与目标路由均保持不变。

如果收窄工具列表后导致搜索或调用工具缺席（或本身也被设为延迟加载），所有被选中的工具 Schema 都会回退为直接全量暴露——因此传入 `tool_names: ["read"]` 依然直接向模型提供 `read`，传入 `tool_names: []` 则不授权任何工具；内核绝不会隐式塞入包装工具。只要某个可调用名原本就在本次冻结的授权集合内，模型即使盲猜直接调用也依然允许执行：延迟加载只是上下文展现优化，并非权限边界。传入非布尔值的 `defer_loading` 会校验失败；内核比对工具 Schema 等价性时仅忽略这一展示层注解。

### Runner 工具路由 {#runner-routes}

指向 Runner 的函数声明在 `function` 旁附带顶层 `route: {kind: "runner", runner_executor_public_id: UUID, tool_name: "served name"}`。可调用名称由声明方命名并在整份声明内唯一（即使两台不同 Runner 底层都服务同名的执行工具，也可暴露为不同可调用名，各自保留精确的描述与参数 Schema）。面向模型的工具声明必须指明具体的 Runner UUID（仅成员手工编排的 Runner 工具步骤才允许省略目标）。发往模型供应商前会剥离路由元数据。格式畸形的路由以 `invalid_tool_route` 拒绝，缺少 UUID 的路由声明以 `runner_target_required` 拒绝。允许在目标 Runner 尚未上线可用时提前保存声明；目标资格与服务能力会在每次执行受理时实时校验。

在执行受理阶段，Nexus 会将显式声明、`kernel_tools` 普通内核定义以及当前所选 Runner 已宣告的模型工具合并在一起。被选中的 Runner 必须包含在 `runner_executor_public_ids` 中且对当前回答者具备准入资格（WebSocket 在线状态不作为资格条件）；未选择 Runner 时不自动导入任何 Runner 工具。`runner_tool_names` 是精确名称白名单：仅从当前所选 Runner 导入匹配的常规模型工具宣告；带有 `mcp` 来源元数据的宣告不会被自动导入，必须使用显式 Runner 路由。所选 Runner 上不存在的名称或仅供操作员调用的无描述宣告不会产出任何工具，系统也绝不会从其他候选 Runner 借用同名工具填补空缺。显式路由指向未服务工具时仍以 `tool_not_served` 拒绝；输入的 `tool_names` 请求了组装结果中不存在的可调用名时以 `tool_not_declared` 拒绝。自动导入的工具会原样拷贝描述与参数 Schema，并自动附上指向该 Runner UUID 的显式路由。

自动导入的 Runner 工具默认保留其底层服务名。若与显式声明的可调用名或内核工具名发生重名冲突，系统会为其分配一个稳定的目标限定可调用名：取原名前 49 个字符 + `__` + 基于完整 Runner UUID、`NUL` 分隔符与底层服务名计算出的 12 位 SHA-256 十六进制摘要（底层 `route` 仍保留原服务名）；若仍存在重名则直接拒绝，绝不静默覆盖。自动导入的 Runner Schema 默认标记为 `defer_loading: true`（若缺少搜索/调用工具则按常规规则回退为直接暴露）。普通内核导入可与显式别名并存，现有的别名宏渲染器会基于最终合并集合解析工具名宏。

### MCP 工具导入与路由 {#mcp-imports-and-routes}

`mcp_tools` 是由 `{connection_public_id, tool_name, name}` 对象组成的显式列表：连接 UUID 标识一个人类托管的外部账号，`tool_name` 为精确的远端工具名，`name` 为暴露给模型的可调用名称。三者均为必填非空字符串，最长 128 个字符且不含 `NUL`；可调用名称不得占用保留内核工具名，也不得与其他声明重名。省略、传 `null` 或传 `[]` 均不导入任何 MCP 工具；不支持通配符或自动订阅未来新增工具。

```json
{
  "mcp_tools": [
    { "connection_public_id": "01900000-0000-7000-8000-000000000091", "tool_name": "search", "name": "work_search" }
  ]
}
```

在常规组装边界上，Nexus 直接读取本地已保存的连接目录，将描述、输入 Schema、可选 `output_schema`、保守副作用画像（conservative `effect_profile`）以及 `route: {kind: "mcp", connection_public_id, tool_name}` 一并冻结在可调用函数旁；组装期间不发生任何远程网络 IO，且这些元数据会在发往模型供应商前剥离。通过 `mcp_tools` 导入的 Schema 默认开启 `defer_loading`，按常规搜索/调用规则决定是否延迟暴露。

显式编写的函数声明同样可以携带相同的 MCP `route`（必须指定具体的连接 UUID 与远端工具名，独立于可调用名）。显式路由与 `mcp_tools` 导入遵循完全一致的当前连接、负责人关系与目录成员检查。事后修改连接名称或刷新远端目录绝不会重定向已受理的执行；凭据绝不会写入声明中。任务重试保留已捕获的 Schema 与路由，但负责人变更、连接禁用或工具从目录撤回仍会阻断新的调用发起。授权边界与执行限制详见 [MCP 连接查询](mcp-connections.md)。

### 受理瞬间冻结的事实 {#what-acceptance-freezes}

已受理的工具定义、当前选定的运行环境以及有序的合格候选 Runner 列表会在受理瞬间一并冻结；后续修改档案配置、更新执行器宣告或切换会话默认偏好仅影响未来的新工作。可选内核工具 `nexus.runners.list` 读取的正是这份冻结的候选列表与当前 Runner——它既不会动态导入工具，也不会篡改已受理的工作。模型若需选用另一套运行环境，可在调用 `spawn` 时传入目标 Runner UUID（省略则继承父执行冻结的选择，传 `null` 则不使用 Runner）。委托子任务（`delegate_task`）与任务级子操作均严格继承父级已受理的工具表面。

### 记忆上限与会话触达范围 {#memory-limits-and-conversation-reach}

`memory_context_limit` 是叠加在会话所选记忆绑定之上的可选权限天花板：`null` 表示不设额外上限；`{"bindings": []}` 表示彻底禁止访问任何记忆。非空上限采用[记忆绑定语法](conversation-memory.md#named-bindings)，但仅允许使用自然根名——即每项 `name` 必须严格等于 `source.scope`，禁止填写具体集合 UUID、显式会话/发言人选择器或执行快照。非空内核上限不强制要求必须包含 `conversation`。示例：

```json
{
  "memory_context_limit": {
    "bindings": [
      { "name": "conversation", "source": { "scope": "conversation" }, "access": "read_write" },
      { "name": "workspace", "source": { "scope": "workspace" }, "access": "read" },
      { "name": "speaker", "source": { "scope": "speaker" }, "access": "read_write" }
    ]
  },
  "conversation_reach": "subtree"
}
```

实际生效的记忆上下文等于“会话所选绑定”与“该上限”的交集：上限绝不会凭空添加会话未绑定的根作用域，且访问权限在 `read` 与 `read_write` 之间取更严格的 `read`；受限档案也无法保留指向当前会话之外的会话记忆别名。提示词记忆注入、技能加载、模型记忆工具、预览与会话记忆上下文管理均受该生效上下文约束（而独立的集合管理接口仍按所有者权限裁决；提示词文档槽位则按编排模板独立生效，不受记忆绑定影响）。

`conversation_reach` 接受 `workspace`、`subtree` 或 `null`（省略或 `null` 采用常规的工作区级触达范围）。设为 `subtree` 会将该执行的跨会话寻址与历史检索工具收窄至“当前会话及其派生的后代子会话树”（并与常规可见性取交集），绝不额外放大访问权。派生子会话（spawn）、分支（fork）与定时调度创建的会话会自动继承父级的 `subtree` 限制，即使后续切换为权限更宽的回答档案也无法突破该收窄边界；而无宿主会话的独立 Run 若配置了 `subtree`，则不存在任何可寻址的会话。

每次执行都会冻结实际生效的记忆绑定、发言人主体与会话触达范围。修改常驻档案仅影响后续新建的常规执行；子工作、重试、重新生成与完成回执邮件均保留已捕获的限制（接收方档案在此基础上只可进一步收窄继承的记忆范围）。发言人解析与跨级委托细节详见[会话记忆绑定与读写](conversation-memory.md#named-bindings)。

### `fallback_models` {#fallback-models}

由完整 `provider/model` 引用组成的有序数组，单条引用最长 193 个字符，整个字段受 64 KiB JSON `envelope_bound` 约束。传 `[]` 声明禁用自动故障回退；在常驻档案声明中省略或传 `null` 会清空列表。初始 `default_model` 与该回退列表彼此独立：系统不会隐式把初始模型追加进回退列表；列表中的重复路由最多只会被访问一次。

每次执行都会捕获当时生效的回退列表；此后修改档案无法改变已受理的工作，也无法向在途自动恢复链追加新候选。人工或调用方可通过[重试失败任务命令](runs.md#retry-a-failed-task)显式让原模型再次尝试。候选可用性在切换前实时判定：已禁用的供应商或模型以及缺失凭据会被直接跳过，不产生供应商 IO 或失败尝试记录；调用方已捕获的模型与供应商约束同样全程生效。

分类器拒答或重试耗尽的可重试传输/服务端故障可推进至下一个合格候选；内容保护拦截、普通请求参数错误或手动 Stop 则不会推进。恢复操作仅替换受影响的模型步骤，已完成的工具结果完好保留。关于选择意图、路由约束、单路由预算与切换事件播报的完整规范（涵盖 Run、直接回复与 `InferenceRequest`），详见[模型选择与故障恢复](models.md#model-selection-and-recovery)。

### `image_model` {#image-model}

供内核生图工具 [`image_generate`](../kernel-tools.md#images) 使用的可选完整 `provider/model` 引用，最长 193 个字符；省略或传 `null` 清空常驻配置。修改该引用时会针对目录校验其是否支持 `image_generation` 工作负载，实际启动生图任务时还会再次检查实时可用性。每次执行都会冻结选定的生图模型：工具调用参数无法动态替换该模型，且生图调用不继承文本模型的 `fallback_models` 列表。

### 内联 Agent 配置 {#inline-agent-configuration}

会话输入的创建与更新、会话上下文估算以及轮次重新生成接口均接受可选的 `agent_configuration` 对象。该对象无需包裹外层 `configuration` 键，直接平铺携带以下配置字段：`tool_definitions`、`kernel_tools`、`runner_executor_public_ids`、`runner_tool_names`、`mcp_tools`、`approval_mode`、`approval_rules`、`prompt_mechanism`、`prompt_template`、`compaction_policy`、`lifecycle_hooks`、`memory_context_limit`、`conversation_reach`、`default_model`、`image_model`、`fallback_models` 与 `delegation_catalog`；此外还可直接携带结构为 `{content, role?}` 的 `system_prompt` 与 `summarizer`。内联声明纯属执行配置值，内部不包含任何 `User`、凭据、角色名或执行器身份。

```json
{
  "agent_configuration": {
    "prompt_mechanism": "default",
    "system_prompt": { "content": "Check the supplied change.", "role": "developer" },
    "kernel_tools": ["nexus.memory.read"],
    "approval_mode": "ask",
    "default_model": "openai_api/gpt-6.2-sol",
    "fallback_models": ["anthropic/claude-sonnet-5-5"]
  }
}
```

内联对象对本次执行的 Agent 配置执行**整块替换**，绝不与常驻档案配置合并；未填写的字段采用声明自身的默认值（例如省略 `fallback_models` 即为空回退列表）。其工具、审批、组装模板、记忆上限与会话触达范围均遵循与常驻档案完全相同的语法；提示词正文受相同字节上限约束且引用的宏必须已注册。操作主体、回答主体、工作区访问权、Runner 准入资格及其他实时门禁依然由各自既有的权限所有者把关。

输入准入阶段会原样保存编排的内联对象，待轮次实例化时解析本次执行选定的工具、提示词、记忆与环境并予以冻结——因此排队中的内联配置输入不会受到后续预设或常驻档案编辑的影响。省略 `agent_configuration` 时，普通输入会在实例化瞬间读取回答者当时的常驻声明并冻结。上下文估算接口执行完全相同的编译过程，但不落库也不预留任何状态。重新生成（regeneration）若未传入新内联对象，则直接复用原候选捕获的声明；若传入新对象，则为新候选整块替换。由委托目录（`delegation_catalog`）创建的子会话（以及从该子会话分叉出的分支）在后续输入省略内联配置时，改为从该会话自身持久持有的默认声明解析（即便首条输入和发起 `spawn` 的父 Run 日后被过期清理，会话级默认声明依然保留）。

### 委托目录（Delegation catalog） {#delegation-catalog}

常驻档案配置与内联 Agent 配置均接受可空的 `delegation_catalog`。每个目录条目包含唯一的 `name`、面向父智能体展示的选择说明 `description`、`model_mode`（`caller` 或 `default`）、可选的 `inherited_tool_names`，以及一份采用上述内联执行语法的叶子 `declaration`（叶子声明内部不得再嵌套 `delegation_catalog`）。父执行已捕获的完整委托目录会自动传递给选中的子会话以支持多层嵌套委托，无需在编排 JSON 中递归重复书写。

`inherited_tool_names` 是由唯一非空可调用名称组成的有界数组，单项最长 128 个字符且不含 `NUL`；省略、传 `null` 或传 `[]` 表示不继承任何工具。执行 `spawn` 时，系统会从直接父级已捕获的工具上下文中将同名工具定义（含精确 Schema 与路由）拷贝进子会话独立的工具声明中；父级不存在的名称直接忽略。多层嵌套委托始终从**直接父级**拷贝，因此顶层目录无法为孙级恢复已在中间父级被剔除的工具。当继承列表非空时，叶子声明必须指定 `approval_mode`，所有继承工具的调用均受该子声明自身的审批策略管辖。应用可利用这一机制实现子智能体的 MCP 工具继承与收窄，同时保持各角色独立的非 MCP 工具配置互不干扰。

`delegation_catalog` 为 `null` 时保留基于持久身份的通用 `spawn` 模式；只要传入了任意数组（包括空数组 `[]`），`spawn` 调用就必须通过 `spawn.declaration` 指明一个已捕获的目录条目，同时拒绝传入 `agent` 身份选择器或省略 `declaration`——因此传入空数组 `[]` 等同于禁止发起任何 `spawn`。被选中的子执行继续沿用父调用方的回答主体身份；委托目录条目不会创建新的 `User`、凭据或常驻 Agent 配置。

子执行的模型选择优先级如下：若 `spawn` 调用显式指定了 `model`/`model_selection` 则以其为准；否则 `model_mode: "caller"` 会沿用发起 `spawn` 的那一轮模型任务当前实际使用的模型（包括此前已发生过的故障回退模型）并继承其选择约束，而 `model_mode: "default"` 则使用所选叶子声明自身的 `default_model`。除非 `spawn` 调用显式替换，否则回退列表归叶子声明自己所有。事后修改常驻委托目录仅影响未来新受理的父执行，不改动在途工作已捕获的目录；后续向已有子会话追加发送消息时，也使用该子会话自己当前的模型与已捕获默认声明，不再回头跟随父会话。

### 工具别名（Aliases） {#aliases}

别名是声明内核工具的另一种方式：凡是带有 `canonical` 字段的条目——例如 `{"name": "Agent", "canonical": "nexus.graph.delegate_task", "params": {"run_in_background": {"maps_to": "wait", "invert": true, "description": "…"}}}`——即代表该 Agent 为该内核工具定制的**专属拼写**（`name` 可平铺在顶层或放在 `function` 内，属于紧凑输入格式）。`params` 将每个别名参数映射到对应的内核参数（`maps_to`），当设置 `invert: true` 时对布尔值取反（取反参数必须自行提供 `description`，因为原内核描述在逻辑取反后语义相反）；`omit` 列出该别名彻底隐藏不暴露的内核参数；顶层 `description` 用于替换内核默认工具描述。工具描述文本中支持工具名**宏**——如 `{{delegate_task}}`、`{{ask}}`、`{{memory_write}}`——内核会在保存声明时用当前档案自己的别名拼写将其渲染固化：落库字节即为渲染后的成品（别名展开为完整函数块并附带映射元数据，同时所有普通内核工具描述中的宏也会同步改写为当前档案声明的名称）；未声明任何别名的档案则与目录原始字节分毫不差。
紧凑语法也可保持原内核短名与 `canonical` 一致，例如 `{"type":"function","function":{"name":"skill"},"canonical":"nexus.skill.load","defer_loading":true}`，用于在不手抄整套内核 Schema 的前提下显式控制延迟加载等展示属性。保留的内核工具名绝不允许指向另一个 `canonical`；显式同名声明优先于自动普通导入。
底层执行权威始终归属 `canonical`：工具路由、保留命名空间与工作区覆盖规则均只认规范名，不认别名；模型以别名发起调用时，内核会将参数还原映射后按规范报文名执行，并在历史记录旁一并保留所用别名（如对话记录的 `calls[].name` / `tool` 以及收件箱行的 `tool_alias`）。允许为同一个 `canonical` 同时声明多个不同拼写（包括保留原名在内）。非法别名会统一返回指明具体错误词的 `validation_failed`：`alias_canonical_unknown`（不是现行内核工具）、`alias_name_reserved`（保留内核名称指向了其他规范工具——内核名禁止改指）、`duplicate_tool_name`（任意两种条目重名）、`alias_param_unknown`（`maps_to` 或 `omit` 引用了不存在的内核参数，或别名参数遮蔽了未省略的原内核参数）、`alias_invert_needs_boolean`、`alias_param_description_required`。改用不同拼写重新声明会像任何其他工具变更一样改变缓存前缀字节（供应商提示词缓存严格按字节前缀寻址）。

正在运行中的轮次继续使用其启动时冻结的字节；新保存的声明将在下一轮实例化时生效。

`lifecycle_hooks` 同样受 64 KiB `envelope_bound` 约束，仅支持四个固定事件名：`turn_start`、`pre_compact`、`post_compact` 与 `stop`。每个钩子条目均必填 `tool` 与 `timeout_ms`，`stop` 钩子还额外必填 `max_continuations`。`tool` 为最长 128 字节、不含 `NUL` 的非空执行器工具名，且不得使用保留的内核工具名；`timeout_ms` 为 `1` 至 `300000` 毫秒之间的整数；`max_continuations` 为 `0` 至 `20` 之间的整数（设为 `0` 允许 `stop` 钩子验收通过最终回答，但绝不允许请求追加新一轮模型续航）。未知事件名或未知条目字段均属校验非法。

### 生命周期钩子 {#lifecycle-hooks}

钩子工具必须由合格执行器通过常规服务宣告与收件箱协议提供服务，但**无需**出现在 `tool_definitions` 中：声明生命周期钩子不会将其暴露给模型主动调用。即便整个档案只有生命周期钩子而未向模型开放任何工具，也依然必须指定 `approval_mode`。钩子任务的 `origin` 为 `kernel`，按针对该来源的审批规则过检。钩子执行失败进入常规的待处理关注（attention）与人工修复流程；用户发起强制停止（Force Stop）则会直接绕过并取消钩子。事件触发顺序与有界 `stop` 续航协议详见[生命周期钩子指南](../../build/lifecycle-hooks.md)。命名 Agent 同样支持配置这些钩子。

## 响应 {#response}

返回 `200` 及更新后的完整档案对象，结构与 `GET /agent_api/v1/profile` 的读取响应完全一致。

## HTTP 响应状态码 {#http-response-status-codes}

| 状态码 | 错误码 | 说明 |
| --- | --- | --- |
| `200 OK` | — | 声明成功，返回当前完整档案。 |
| `400 Bad Request` | `parameter_missing` | 缺少 `configuration` 根字段或其值不是对象，或者非空的 `prompt_documents` 根字段或所属槽位不是对象。 |
| `401 Unauthorized` | `unauthorized` | 凭据缺失、不可用，或不是成员平面凭据。 |
| `403 Forbidden` | `not_agent` | 人类成员不存在可写入的 Agent 配置声明。 |
| `403 Forbidden` | `not_authorized` | 获取声明锁时发现当前 Agent 已失去有效资格。 |
| `422 Unprocessable Content` | `validation_failed` | 枚举值超出词表；声明了工具或钩子却缺少 `approval_mode`；审批规则畸形（出现第 7 个键、缺少 `tool`、`verdict` 或 `origin` 超出各自的三个枚举值、有 `match` 无 `path`、通配符模式无法编译）；工具列表、回退列表、规则列表、压缩策略、生命周期钩子或组装模板格式畸形或超出字节上限；选用 `assembly` 却未提供 `prompt_template`，或模板不符合语法（错误消息会给出 JSON Pointer 路径）；或者变更后的 `default_model` / `image_model` 目录身份或工作负载非法（错误消息携带模型解析器给出的原因）。所有错误消息均会指明具体字段。临时不可用状态不会拒绝保存声明，在真正执行时才会检查实时可用性。 |
| `422 Unprocessable Content` | `prompt_document_invalid`, `prompt_document_too_large`, `prompt_document_macro_unknown` | 任一替换提示词文档未通过槽位校验；配置块与两个文档槽位均保持原状不变。 |
| `429 Too Many Requests` | `rate_limited` | 常规调用方速率配额或宽泛源 IP 兜底配额已耗尽。 |
