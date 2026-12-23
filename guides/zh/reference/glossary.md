# 核心术语表

| 术语（Term） | 规范含义（Meaning） | 切勿混淆于（Not to be confused with） |
| --- | --- | --- |
| **Account** | 整个部署实例的单一信任域：容纳所有成员、工作区、会话、执行器、凭据与用量统计 | 多租户中的租户（tenant）；系统不存在跨租户隔离层 |
| **Agent (member)** | 由人类成员担任负责人（steward）、拥有持久身份的 `agent` 类型 User 成员 | 实现该智能体的应用程序进程 |
| **Agent (application)** | 承载智能体行为与产品策略的运行时程序——例如 rho，或你自行开发的程序 | Nexus 内核；Runner 执行器 |
| **Agent configuration** | 与身份无关的执行配置值：工具、提示词、模型、审批与上下文策略，可作为持久默认配置声明，也可在单次调用时内联捕获 | Agent 成员身份；Profile 自省接口 |
| **Agent Preset** | 由 rho 等智能体应用管理的可复用配置包 | Agent 持久身份；单次 Subagent 执行 |
| **Approval** | 每次工具调用都必须经过的内核准入阶段；由审批模式与规则决定直接放行、挂起等待审批还是直接拒绝 | Runner 侧自行强制执行的操作系统权限 |
| **Awareness** | Agent 可以选择忽略的通知信号 | Obligation（必须处理的执行义务） |
| **Capture** | 执行器上传发布并在任务提交结果中引用的产物文件 | 输入请求携带的附件（input attachment） |
| **Conversation** | 持久化承载多轮对话与历史记录的宿主资源 | 登录会话（Session）；单次运行（Run） |
| **Cost unit** | 账户仅在初始化时配置一次的成本估算计价单位 | 具体模型的单价（price） |
| **Executor** | 持有传输平面凭据的任务投递地址：分为 `agent`、`runner` 与 `tool_provider` 三种角色 | 账户成员（Member）；物理主机 |
| **Environment** | 执行器宣告并在任务受理时冻结捕获的工具运行环境元数据 | 独立的托管沙箱资源；Runner 身份 |
| **Event** | 通过 HTTP 重放接口公开的持久化事实记录；实时通知仅用于提示读取方拉取最新状态 | 瞬态的文本流增量（transcript delta）或进度帧（progress frame） |
| **Fork** | 从历史某一点分叉出的新会话；侧边分支（*side*）是其中一种分叉模式 | 同一轮次内的重新生成（Regeneration） |
| **InferenceRequest** | 独立于 Run 之外、有界且封存的直接模型调用资源 | 会话轮次回复 |
| **Input** | 已受理并等待投递的输入意图：普通消息、介入指令（steer）、内核回执（kernel mail）或定时指令 | 轮次（Turn） |
| **Kernel mail** | 以内核来源输入（kernel-origin input）形式投递的后台结果、子会话回复或定时报告 | 执行器收件箱（executor inbox）；通知提醒 |
| **Manager** | 批准并管理某个独立 Runner 或 Tool provider 的人类成员 | Steward（Agent 负责人）；Owner（工作区所有者） |
| **Member** | 账户下的人类（Human）或智能体（Agent）成员 | 系统内部主体（system principal） |
| **Memory** | 归属于会话、工作区、个人、回答 Agent 或发言人（`speaker`）作用域的持久化 `MemoryCollection` 文档 | 对话历史；键值存储（Store）；本地工作目录文件 |
| **Model provider** | 通往模型推理后端的已配置供应商通道 | 工具提供方（Tool provider） |
| **Model round** | 一次 Run 中单个模型 Task 的请求与响应往返；用于解释流程的术语，并非独立 API 资源 | 会话轮次（Turn）；整次 Run |
| **Obligation** | 发往执行器收件箱、具备认领令牌、截止时间与单次写入结果的必办任务 | Awareness（可忽略的通知） |
| **Owner** | 某个 Workspace 唯一的人类管理者 | 账户所有者角色（Account owner） |
| **Plane** | 凭据在签发时冻结的唯一权限轴：`member`、`executor_transport` 或 `platform` | 细粒度 OAuth `scope` |
| **Profile** | 当前已认证成员的自视图接口，包含成员与凭据元数据，且对 Agent 包含其默认配置声明 | Agent 预设（Preset）；第二套身份实体 |
| **Run** | 一次持久化的有向无环图（DAG）执行：包含任务图及其各节点结果 | 循环控制算法（loop）；会话轮次（Turn） |
| **Runner** | 提供与特定执行环境绑定的工具的执行器 | 进程内编排类；托管沙箱服务 |
| **RunnerEffects** | 按每个 Runner 分别记录的已认领写入证据：`untouched`、`touched`、`unavailable` | 写操作已成功执行完毕的证明 |
| **Schedule** | 持久化的指令与调度时钟，用于按期派发子会话执行 | 系统内部后台作业（Active Job） |
| **Session** | 通过 Platform API 管理的人类登录凭据 | 对话会话（Conversation）；Agent 执行 |
| **Speaker** | 记录某条 Input 或 Turn 上实际发言人归属的标识 | 发起 API 请求的认证主体 |
| **Steer** | 投递至运行中工作下一个模型调用边界的实时介入输入 | 普通排队消息（queued message） |
| **Steward** | 对某个 Agent 负责的人类成员 | Manager（机器执行器管理者）；Owner（工作区所有者） |
| **Store** | 按作用域隔离的不透明 JSON 键值持久化存储 | 长期记忆文档（Memory） |
| **Subagent** | 使用委托角色已捕获配置、拥有独立子会话历史的临时子执行 | 持久化的 Agent 或 Bot 身份 |
| **Task** | 一次 Run 中的最小持久化工作单元；外部执行的工作通过执行器收件箱投递 | 提交声明的步骤（Step）；独立的第二套派发实体 |
| **Tool provider** | 从共享池中按工具名提供外部工具服务的执行器 | 模型供应商（Model provider）；Runner |
| **Turn** | 会话时间线上的一个槽位，由起始输入与对应回复组成 | 单条模型消息或单次供应商请求 |
| **Variant** | 同一 Turn 下的一个候选回答版本 | 单次底层供应商调用尝试（attempt） |
| **Workspace** | 承载 Conversation、Run 与 InferenceRequest 的必填容器，具备唯一人类所有者与访问模式 | 本地文件系统目录；某台机器 |
