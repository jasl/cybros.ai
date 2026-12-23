# 路线图

本页列出的是后续演进方向，而非当前已交付的行为。本手册中的其他所有页面均严格描述当前版本部署实例的实际能力。

## 面向 macOS 与 Linux 的桌面 Runner {#desktop-runners-for-macos-and-linux}

Cybros 不提供云端托管沙箱。对于“智能体在哪里干活？”这一问题，Cybros 给出的答案始终是在你自己掌控的机器上运行 Runner；下一步演进方向是为 macOS 与 Linux 个人桌面环境打包专属桌面 Runner：直接操作用户本地的文件、桌面应用与浏览器，同时沿用现有 Runner 完全一致的纯出站传输、审批规则与副作用记录机制。驱动屏幕界面的 Runner 同一时刻只认领并执行一个任务——这一排他约束由 Runner 自身在认领环节强制保证；而拥有独立工作目录的文件与 Shell 工具则无需此类串行排他限制。

当前现状：支持默认套件内置的容器 Runner、通过宿主机安装脚本部署的宿主机 Runner，以及独立的 Runner 容器。Runner 在认领任务前会先预留本地工作池准入容量，但尚未按能力类别强制执行排他锁；桌面级计算机操控（computer-use）工具尚未包含在内。详见[部署 Runner](../runners/deploy.md)。

## SDK 包分发 {#sdk-distribution}

Ruby、TypeScript 与 Rust SDK 目前以源码包形式包含在仓库中。在完成源码级验收与发版准备工作后，将正式发布至各语言的公共包管理仓库。当前客户端接入方式与预发布阶段的兼容性策略请参阅 [官方 SDK 总览](../build/sdks.md) 与[构建你自己的 Agent](../get-started/build-an-agent.md)。

## 更多消息平台 {#messaging-platforms}

后续接入的更多即时通讯平台将复用 rho 统一的 Bot 与会话归属模型，同时保留各平台独立的身份鉴权、长连接管理与消息投递语义。更多平台的扩展将在 Telegram 完整验收通过后推进。

当前现状：[Agent 预设（Presets）](../use/agent-presets.md) 提供可捕获复用的配置，[子智能体角色](../use/sub-agents.md#publish-and-use-subagent-roles) 使用独立的子会话记忆启动临时委托工作。持久化 Bot 绑定唯一的[Telegram 目标会话](../use/telegram.md)，多个 Bot 可共享同一个底层连接，并各自维护当前活跃会话与历史记录。发送 `/new` 会立即创建并切换到新会话，而已受理的工作仍在原会话中继续完成；归档规则详见[Bot 会话](../use/conversations.md#bot-conversations)。左侧边栏将浏览器 WebUI 的 **Conversations** 与 **Bots** 分开展示。

## 工作控制台 {#work-console}

Nexus 浏览器控制台支持查阅可读的会话与 Run、[导出保留期证据包与工作区数据](../operate/export-data.md)、处理待关注挂起项（Attention）以及查看固定滚动七天窗口的用量汇总。人类用户可在控制台中[连接 Agent](../operate/connect-agent.md) 并检视其已发布的配置声明；提示词编辑、日常对话输入提交与定时任务创建则由各应用通过 Agent API 负责。控制台还支持显式的[会话成本上限恢复](../operate/recover-conversation-cost.md)、[待投递输入的查看与取消](../operate/read-conversation-inputs.md)、带精确候选匹配的单工作区历史搜索，以及[定时调度生命周期管理](../operate/schedules.md)。当前完整能力请参阅[查看并恢复运行工作](../operate/work-console.md)。目前会话全文搜索范围限定在当前选定的单个工作区内。

按能力分组声明内核工具集的机制已随 SDK 正式提供（如 `CybrosAgent::Toolsets`，详见 [官方 SDK 总览](../build/sdks.md)），支持显式检查点恢复的[单会话成本上限](../build/usage-and-cost.md#limit-one-conversations-cost)也已交付可用。

## 中文支持 {#chinese}

Nexus 已内置简体中文（`zh-CN`）界面，每位用户可在浏览器的 **Settings → Profile** 中独立选择显示语言；对外官网与全站使用及参考文档也已在 `/zh/` 下提供完整的简体中文版本。下一步是完善 `rho` 及其插件的运行时本地化语言包目录（localization catalogs）：rho 及其所有插件——包括作者可能使用任意母语编写的第三方插件——统一遵循同一套约定，每个插件可按需附带静态语言目录文件并调用永不抛出异常的统一查询 API。未附带语言目录的插件直接显示源码中编写的原始文本；仅附带单一语言的插件始终显示该语言；附带多套语言目录的插件优先匹配当前用户的语言偏好，未命中时自动回退至英文。

## 稳定版发布 {#stable-release}

在滚动发布阶段成熟后，将推出稳定版发布通道（stable channel），为已部署数据库提供平滑的增量迁移并冻结公开 API 契约。详见[发布与兼容性](release-and-compatibility.md)。

## 不在计划内的事项 {#not-planned}

- **官方托管云沙箱。** 工具与代码执行始终留在你自己掌控的基础设施上。
- **从 Nexus 反向回调应用的 Webhooks。** 所有组件统一向 Nexus 发起出站连接；持久化游标重放配合 Action Cable 实时订阅已完整覆盖应用集成需求，无需反向拨入。
- **多租户隔离层。** 一个部署实例就是一个由受信任成员组成的单一 Account。面向公网的多账户托管服务将是基于同一内核构建的另一款独立产品。

Windows 平台 Runner 与桌面操控能力（含屏幕共享与桌面键鼠输入）属于独立的实验性探索方向，其完整设计与实现将在当前已受支持的 PTY 终端及通用实时信令/中继机制之外独立规划推进。
