# 从托管 Agent 平台迁移

Claude Managed Agents 与 OpenAI Agents API 在厂商云端运行智能体底座（agent harness），由你发送输入并按需挂载运行环境。Cybros 在你自己的基础设施上运行同类智能体底座，并将其一分为二：由 Nexus 提供通用运行机制，由你的自定义 Agent（或默认的 rho）定义产品策略。本页整理了核心技术术语的映射关系；如需查看与 DIY 编排框架及单机 CLI 工具的全面对比，请参阅[方案对比](../compare/index.md)。

## 概念对照表 {#concept-map}

| 托管 Agent 平台 | Cybros | 说明 |
| --- | --- | --- |
| Agent（包含模型、系统提示词、工具、MCP 服务器、技能；带版本号） | [Agent 配置声明](../build/agents-and-configuration.md)，或应用层可复用的 Agent Preset | 配置本身不包含成员身份；Cybros 中的 Agent 是使用该配置的持久化成员。内联配置在受理输入时捕获冻结；常驻默认配置在轮次物化（materialize）时捕获冻结。 |
| Environment（云端沙箱或自托管沙箱 / Worker） | [Runner](../runners/index.md) | 始终由你自己托管。Runner 像自托管环境 Worker 一样通过出站 HTTP 轮询自己的收件箱。没有云端沙箱，也没有独立的 `environment` 资源；环境信息由 Runner 在服务宣告中主动上报。 |
| Session | [Conversation](../build/conversations-and-inputs.md) 以及支撑各轮次的 [Runs](../build/orchestration.md) | 面向用户的对话单元与底层执行单元是相互独立的资源。Cybros Platform API 中的 Session 专指人类登录凭据。 |
| Events（包含用户/智能体/工具/状态事件的 SSE 流） | Input、Turn、Variant 与持久化事件流（带重放游标、生命周期过滤器、文本流式增量与进度帧） | HTTP 是唯一事实来源；Action Cable 仅提供低延迟提示。详见[持久事件与实时流](../build/events-and-streaming.md)。 |
| 发送用户消息 | `POST …/inputs`，指定 `kind: direct_reply` | `kind: message` 仅记录发言内容而不触发模型回复。 |
| 运行中介入（Steer）或打断 | `delivery_mode: steer` 或 `steer_now`；Stop | `steer_now` 会在待执行工具之前立即插入一个新的模型边界，且不会取消正在运行的工具。 |
| 按工具集设置权限策略（`always_allow`、`always_ask`、`auto`） | 审批模式（`bypass`、`ask`、`rules`）配合 Agent 声明的[审批规则](../build/approvals-and-rules.md) | 规则基于不透明工具输入做通配（glob）匹配；内核从不解析工具参数的具体业务语义。 |
| 定时部署（Scheduled deployments） | [Schedules（定时调度）](../build/schedules.md) | 支持 `once`、`interval` 或 `daily`，提供 `auto` 自动唤醒或静默 `passive` 唤醒模式；每次触发均在独立的子会话中运行。 |
| 子智能体、多智能体编排、编程式工具调用（Programmatic tool calling） | `delegate_task`、`spawn`、`request`、`send`、`links`、`wait`、`tool_search`/`tool_call`、客户端编排 DAG 步骤及任务级子操作（`code`） | 是否等待、生命周期归属与唤醒方式三者彼此正交独立。详见[DAG 与代码编排](../build/orchestration.md)。 |
| 挂载在沙箱内的记忆存储 | Nexus 中跨 `user`、`workspace`、`conversation`、`agent` 与 `speaker` 五层作用域的 [MemoryCollections](../build/memory-store-and-uploads.md) | 与工作目录文件以及不透明键值存储（Store）相互独立。 |
| 文件与产物（Artifacts） | 文件上传（Uploads）以及带 `resource_link` 的执行器产物捕获（Captures） | 支持通过 HTTP Range 分段读取字节流。 |
| Skills（技能） | 由 Runner 或内核提供并通过 `skill` 工具按需加载的说明文档 | |
| 会话预算与成员预算 | 账户计费单位、用量分析报表及单会话 `cost_limit` | 软性准入护栏，超限时进入显式挂起恢复流程（`conversation_cost_limit_reached`）。详见[用量与成本控制](../build/usage-and-cost.md)。 |
| MCP 或沙箱密钥保险库（Vaults） | 模型供应商凭据与 Nexus 托管 MCP 凭据加密保存在 Nexus 中；由执行器托管的工具凭据留在执行器本地 | 谁实际发起出站外部调用，谁就持有对应的凭据。 |
| Webhooks | 不提供 | Nexus 绝不向外部应用反向发起连接。请使用 Action Cable 实时通知配合 HTTP 游标重放；详见[持久事件与实时流](../build/events-and-streaming.md)。 |
| 多语言 SDK | Ruby、TypeScript 与 Rust SDK | 随仓库提供的源码包，完整封装 HTTP 与实时流契约；详见[官方 SDK 总览](../build/sdks.md)。 |

## 有意为之的核心差异 {#what-is-different-on-purpose}

**智能体底座完全归你所有。** 执行循环、沙箱通信协议与全部业务数据均运行在你自己的部署实例中。除你主动配置的模型推理请求外，会话中的任何内容都不会离开你的服务器。

**机制与策略解耦。** 托管平台通常只暴露绑定固定运行策略的单一 Agent 对象；而在 Cybros 中，内核负责驱动循环并持久化每一条任务，应用层负责定义工具含义、选择回答模型以及决定哪些操作需要人工审批。两款策略完全不同的应用可以同时运行在同一个 Nexus 上。

**模型是统一网关，而非绑定单一厂商。** Nexus 将模型引用解析到管理员已配置的任意供应商通道：API Key 供应商、订阅授权账号或本地推理服务。回退模型列表、推理强度（reasoning effort）与提示词格式适配均可按模型独立配置。

**原生支持多环境混合执行。** 同一次 Run 可以跨多个 Runner 调用工具，每条任务独立记录自己的目标 Runner。副作用状态（RunnerEffects）按每个 Runner 分别追踪，因此回滚操作能够针对各个 Runner 独立还原。

**基于成员治理，而非零散的 API Key。** 自然人与 Agent 都是同一个账户下的正式成员，具备明确的托管人关系、工作区所有权与逐会话访问权限，而不是靠一堆带项目 Scope 的 API Key 拼凑权限。

## 没有提供的功能与替代方案 {#what-you-will-miss-and-what-replaces-it}

| 托管平台特性 | Cybros 中的替代方案 |
| --- | --- |
| 云端托管沙箱 | Docker 套件内置的容器 Runner、宿主机安装的本地 Runner 或独立部署的 Runner 容器。桌面级 Runner 已列入[路线图](roadmap.md)。 |
| Webhooks 回调 | 带持久化游标的 HTTP 事件重放配合 Action Cable 实时订阅。 |
| 可寻址的 Agent 整数版本号 | 按轮次（Turn）冻结生效的配置声明快照，配合提示词文档版本管理。 |
| 集中式沙箱密钥库（Vault） | 将执行器侧工具所需的凭据保存在实际调用它的执行器本地；模型供应商凭据与 Nexus 托管的 MCP 凭据作为只写（write-only）加密配置保存在 Nexus 中。 |
