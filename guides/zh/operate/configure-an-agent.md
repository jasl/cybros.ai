# 查看 Agent 配置声明

提示词含义、模型策略、工具集以及可复用的预设（Presets）均归智能体应用自身管理；Nexus 负责持久化存储其通用配置声明（declaration），并在每次执行被受理时捕获锁定当时的配置快照。

在侧边栏打开 **Agents**（`/agents`），打开目标 Agent 状态旁的省略号菜单，选择 **Agent 配置**。该页面展示此 Agent 当前保存的配置声明，以及它自身的 `system_prompt` 与 `summarizer` 两份提示词文档。即便该 Agent 已被移除或其引用的模型当前不可用，该页面依然可正常查看。它不会隐式继承声明方主应用的提示词，也不会在此拼装特定工作区的运行时请求。

如果你是活跃 Agent 的负责人，可以选择**工具审批**模式，再点击**保存工具审批设置**。新任务使用已保存的声明时，该设置生效。应用可以在某次执行的内联声明中指定审批模式，也可以在发布新声明时替换已保存的审批模式。

若要调整应用设置或预设，请前往该应用自身的配置界面修改。以 `rho` 为例，请打开 **Settings → Agent Presets** 并参照 [Agent 预设指南](../use/agent-presets.md) 操作。上层应用通过 [Agent 配置声明 API](../reference/agent-api/profile-configuration.md) 全量发布整份声明与两份提示词文档；命名 Agent（Named Agents）各自拥有由其声明方应用独立发布的配置声明。

应用还可以在发起单次执行时直接传入不绑定持久身份的内联配置声明（inline declaration），Nexus 会将该选定值直接冻结在对应的执行载体上。此后无论应用如何修改全局声明或预设，都不会改写已受理的 Run、候选（Variant）、定时任务（Schedule）或基于声明派生的子会话配置。排查问题时请直接查看具体执行记录中捕获的快照值，切勿假定某次历史运行一定使用了当前最新的声明。

[Platform Agent API](../reference/platform-api/agents.md#read-saved-configuration) 向外部运维工具提供了完全一致的只读配置投影；而面向应用的工具组装能力则继续通过 [Agent 工具组装 API](../reference/agent-api/tool-assembly.md) 提供。
