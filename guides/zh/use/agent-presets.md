---
title: "Agent 预设（Presets）"
description: "编辑可复用的指令提示词、模型策略与工具权限，并为新建会话与 Bot 指定默认预设。"
---

# Agent 预设（Presets）

打开 **Settings › Agent Presets** 即可编辑可复用的智能体行为配置。一份预设（Preset）包含系统指令提示词、初始模型选择、回退模型列表与工具权限配置；它本身不包含对话成员身份、会话历史、长期记忆或外部渠道凭据。

预设库属于 rho 应用层维护的配置库：Nexus 仅负责[检视已发布的配置声明](../operate/configure-an-agent.md)并在任务启动时捕获冻结执行参数，预设的编辑与选用全部在 rho 内完成。

初始预设库内置了 **Personal**、**Peer**、**worker**、**planner**、**explorer** 与 **reviewer** 六项预设，它们的名称与描述均可自由修改。选中或复制一份预设并不会自动创建新的 Bot 身份。

默认内置的 **planner**、**explorer** 与 **reviewer** 具备本地文件只读能力，且在 Runner 启用了 **Web reader** 插件时可调用 `web_fetch` 读取网页；**reviewer** 还额外开放了 `bash` 工具以便运行相关测试与检查命令。

## 编辑预设 {#edit-a-preset}

1. 在预设库中点击目标预设名称。
2. 编辑其名称、用途描述与 **System prompt**（系统提示词仅需填写该预设特有的角色指令，rho 会自动拼装通用的执行规范与记忆使用指引）。
3. 选择其初始模型与故障转移回退策略。
4. 分别针对 **Nexus and application tools**（内核与应用工具）和 **Runner tools**（环境执行器工具）独立选择 **All available tools**（全部可用工具）或勾选指定工具名称。
5. 在 **MCP connections and tools** 区域，关闭不希望该预设使用的 MCP 连接或单个工具。
6. 点击 **Save** 保存。若校验未通过被拒绝，界面会完整保留你的当前修改草稿并提示具体原因。

点击 **Duplicate** 会复制当前配置并以新名称创建一份独立预设（不会一并复制已发布的子智能体角色状态）。点击 **Remove** 会删除该预设及其关联的角色发布记录；删除前请先将仍引用它的全局默认项或 Bot 切换到其他预设。

## 连接 Nexus MCP 工具 {#connect-nexus-mcp-tools}

在 Nexus 个人设置中创建 HTTP MCP 连接、配置鉴权凭据并刷新工具目录（可直接点击预设页上的 **Manage MCP connections in Nexus** 跳转过去）。你的主智能体（Main Agent）与名下所有 Bot 均可直接使用你本人的 MCP 连接，无需逐个 Agent 单独授权。同一套预设面板也统一管控通过本地 `rho.mcp` 插件配置的各类 MCP 服务器（涵盖本地 `stdio`、流式 HTTP 以及 CLI OAuth 连接）。

所有可用连接及其工具默认均处于开启状态。你可以在 **MCP connections and tools** 中一键关闭整条连接，或精细关闭其中的个别工具；重新开启某条连接时会原样保留此前对单个工具的勾选状态。除非整条连接已被显式关闭，后续新接入的 MCP 服务或刷新发现的新工具都会自动对未来任务开放。当前暂时离线的已保存排除项依然在界面中可见可编辑。MCP 选择器与常规的应用工具、Runner 工具选择器彼此独立。

多个身份共享或复制同一份预设时会一并复用这些 MCP 选择；用途设为对外服务（**External requests**）的 Bot 同样遵循所选预设的 MCP 配置。子智能体（Subagent）会先继承其直接父任务当前生效的 MCP 工具集，子角色预设可以在此基础上进一步关掉更多连接或工具，但绝不能重新打开已被直接父任务禁用的工具——子智能体继续向下派生嵌套子智能体时同样受此单向收窄约束。

当多个不同 MCP 服务提供了同名远程工具时，rho 会为其分配稳定的限定可调用名称（callable names）加以区分，审批规则也可直接针对该可调用名称编写。在预设中开启某个工具并不会把原本要求人工确认的 **ask** 规则变成自动放行。对外服务的外部 Bot 始终保留其[与用途绑定的审批约束](sub-agents.md#purpose-and-memory)。已经被 Nexus 受理的在途工作继续沿用其启动时捕获的连接、工具 Schema 与选择结果。

Nexus 托管的 HTTP MCP 工具由 Nexus 内核直接走标准审批、任务调度与结果提交流程执行，完全不需要额外部署 Runner；而 `rho.mcp` 插件则自行维护本地传输通道与本地凭据（本地连接需由符合资格的应用进程或 Runner 提供服务，且编辑器通过协议临时注入的 MCP 连接仅限原会话作用域内可用）。HTTP MCP 接入方式详见 [HTTP MCP 智能体实战](../build/http-mcp-agent.md)，本地 MCP 插件详见[插件与 Code Mode](plugins-and-code-mode.md)。

## 选择默认预设 {#choose-defaults}

页面上的 **Default Presets** 卡片用于分别指定 **Web conversations**（浏览器主智能体会话）与 **New Bots**（新建 Bot 时的初始选项）所引用的预设。这两处保存的都是指向预设库条目的引用指针，而非各自独立维护的配置副本。

已受理的工作始终保留受理瞬间捕获的配置快照；修改某个预设或切换默认预设不会中途改写 Nexus 已经受理的运行任务。

## 配置模型与回退策略 {#choose-models}

**Settings › Defaults › Default model** 掌管 rho 实例的全局初始模型。每个预设的 **Initial model** 既可以单独指定另一条模型路由，也可以继承该全局默认模型。故障转移回退列表（Fallback list）与初始模型选择相互独立：

| 回退设置选项 | 行为说明 |
| --- | --- |
| **Inherit global fallback list** | 继承使用 **Settings › Defaults** 中配置的全局有序回退列表。 |
| **No fallback** | 为该预设彻底禁用自动模型切换。 |
| **Custom ordered list** | 用此处指定的候选模型及先后顺序整体替换全局回退列表。 |

可通过 **Add model**、**Move up**、**Move down** 与 **Remove** 调整候选顺序；初始模型本身绝不会被隐式塞进回退列表中。在底层配置结构上，预设未设置该字段或值为 `null` 表示继承全局列表，传入数组表示整体替换，传入空数组 `[]` 表示禁用回退。

在模型选择模式上，预设还提供 **Use the Preset's initial model**（使用预设自身的初始模型）与 **Follow the delegator**（跟随委托方模型）两种策略。当该预设被发布为子智能体角色时，选择后者会让子任务直接沿用发起委托那一轮当前实际生效的模型，并一并继承其模型与供应商约束；若委托调用时为该次任务显式点名了特定模型，则以显式指定为准。子会话创建后，后续发往该子会话的补充消息会继续沿用子会话自己当前的模型，而不会再次回查父会话。这两项策略不会改动全局默认模型，也不会把父子两边的回退列表拼接合并。

保存预设后，可前往 **Settings › Subagent roles** 将其发布为具名子智能体角色，并填写供父智能体判断何时选用它的角色说明。角色发布只是指向该预设的引用，提示词、模型和工具依然回到此处集中编辑。关于子任务的上下文隔离与记忆规则，请参阅[发布与使用子智能体角色](sub-agents.md#publish-and-use-subagent-roles)。

当前不可用的候选模型会在发起上游调用前直接跳过。任何自动模型切换都必须满足该次执行捕获的模型与供应商约束，显式禁止回退的指令始终具有最高约束力。有限重试次数与精确模型等价性判定规则详见[模型选择与故障恢复参考](../reference/agent-api/models.md#model-selection-and-recovery)。

## 导入与导出 {#import-and-export}

点击 **Import Preset** 可将本地 Markdown 或 JSON 文件导入为预设库中的新条目，导入时可按需指定新的显示名称。重复导入同一份文件会新增另一条独立预设，不会覆盖已有预设，也不会创建 Bot；格式校验不通过的文件会保持弹窗打开以便修正。

打开任意已保存预设，点击 **Export Markdown** 或 **Export JSON** 即可导出配置。导出文件不包含公开 UUID、子角色发布记录、会话历史、记忆内容、Bot 用途标记、主工作区或任何连接凭据；复制（Duplicate）与导入（Import）得到的新预设同样默认不带角色发布状态。

Markdown 格式使用 YAML Frontmatter 存放结构化字段，并将系统提示词正文写在下方：

```markdown
---
name: Code review
description: Review a supplied change for concrete defects.
model_mode: follow
fallback_models: []
tools: [memory_read, session_read]
runner_tool_names: [read, grep]
---
Read the supplied change and report actionable defects with evidence.
```

扁平导入格式支持的字段包括：`name`、`description`、`system_prompt`、`model`、`model_mode`、`fallback_models`、`tools`、`runner_tool_names`、`mcp` 与 `prompt_template`。其中 `name` 默认取自文件名，`description` 为必填项；`model_mode` 取值为 `default` 或 `follow`（传入 `model: inherit` 会自动映射为无初始模型覆盖的 `follow` 模式）；工具列表同时支持数组或逗号分隔字符串；包含未受支持未知字段的文件会被明确拒绝。

`mcp` 字段保存 `disabled_connections` 与 `disabled_tools` 两个数组（默认均为空数组）。其中 Nexus 托管连接引用格式为 `{source: "nexus", connection_public_id}`，rho 本地托管连接引用格式为 `{source: "executor", executor_public_id, server_key}`；禁用单个工具的条目在此基础上额外附带 `tool_name`。这些标识符指向当前部署实例中的连接资源，导入预设文件本身不会创建或复制外部连接。底层 Agent API 中的 `mcp_tools` 则是 rho 根据上述排除规则编译生成的精确执行导入清单。

导出文件采用包含 `name`、`description` 与 `configuration` 的完整结构，无损保留全部执行参数、`null` 继承语义与空数组配置（Markdown 导出仍将提示词正文置于文件主体）。外部文件仅在执行导入那一刻一次性读取入库，后续修改磁盘上的原文件不会联动改变已导入的预设。

点击 **Import project Presets** 会依次扫描守护进程当前工作目录下一层的 `.agents/agents/` 与 `.claude/agents/` 目录，读取其中受支持的 `.md` 与 `.json` 预设文件，并逐一汇报被跳过的文件及原因。仅仅把文件放在上述目录中并不会在运行时被自动隐式加载。

命令行同样提供完整的预设管理子命令：

```sh
rho presets
rho presets import
rho presets import reviewer
rho presets import-file reviewer.json
rho presets export PRESET_PUBLIC_ID md > reviewer.md
rho presets export PRESET_PUBLIC_ID json > reviewer.json
rho presets duplicate PRESET_PUBLIC_ID "Review copy"
rho presets rm PRESET_PUBLIC_ID
```

## 发布子智能体角色元数据 {#publish-role-metadata}

在预设编辑页内部，**Subagent roles** 卡片提供了 **Manage Subagent role** 快捷入口，点击后会打开 **Settings › Subagent roles**：你可以在那里填写引用当前预设的角色名称与选用说明并完成发布，或者选择 **Unpublish role** 在保留预设本身的前提下撤下角色元数据。发布子角色不会创建持久化 Agent 成员身份、会话或运行中任务。

主智能体与各个 Bot 通过已发布的角色以冻结配置和独立子会话记忆派生委托任务。关于子角色运行机制以及选用预设的持久化 Bot 身份详情，请参阅[Agent、Bot 与子智能体角色](sub-agents.md)。
