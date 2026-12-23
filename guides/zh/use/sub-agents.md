# Agent、Bot 与子智能体角色

**主智能体（Main Agent）** 是 rho 用于浏览器 Web 会话的默认持久身份。**Bot** 则是独立的持久身份，各自拥有专属名称、用途定位、欢迎语以及所选用的 [Agent 预设（Preset）](agent-presets.md)。指令提示词、模型选择、回退模型列表与工具集统一由预设定义；多个身份共用同一份预设并不会共享彼此的会话历史或私有记忆。你名下的 MCP 连接默认对主智能体与所有 Bot 开放，每个身份可通过所选预设[按需关闭特定连接或工具](agent-presets.md#connect-nexus-mcp-tools)。

在 Nexus 内核中，每个 Bot 都保存为你账户名下的一个命名 Agent（Named Agent），拥有 `@<name>` 句柄，无需单独签发凭据或分配独立执行器地址。左侧边栏的 **Bots** 页面统一管理每个 Bot 的当前会话、历史记录、主工作区（Home Workspace）与外部渠道配置。多个 Bot 可以共享同一条 [Telegram 连接](telegram.md#connect-a-bot)，各自固定绑定一个私聊、群组或群组话题（Topic）目标。

工作区所有者可将每个 Bot 的[工作区通信模式](../operate/workspaces-and-access.md#agent-messaging)设为 **Public**（公开）或 **Private**（私密）：Public 允许工作区内任何符合资格的 Agent 向其发起联系；Private 则仅允许白名单内的发送方及它自己联系。即使由同一个 rho 实例承载，每个 Bot 也都拥有各自独立的通信策略。

## 创建或编辑 Bot {#create-or-edit-a-bot}

1. 在左侧边栏打开 **Bots** 并点击 **New bot**，或打开已有 Bot 的 **Settings**。
2. 填写唯一标识名称（name）、显示名称与描述。其中唯一标识名称会成为其 `@handle` 句柄，创建后不可修改。
3. 在用途定位中选择 **Personal**（个人自用）或 **External requests**（接待外部访客请求）。
4. 选择一份 **Agent Preset**（新建 Bot 默认预选 **Settings › Agent Presets** 中配置的 **New Bots** 默认预设）。
5. 保持 **Subagent** 开启以允许其派生后台子工作器，或将其关闭使该 Bot 直接在主会话内同步完成所有工作（新建 Bot 默认开启）。
6. 为欢迎语（**Introduction**）选择默认模板、自定义静态文本或禁用，然后点击 **Create bot** 或 **Save**。
7. 在发起该 Bot 的第一场对话前，请先选定并保存其 **Home Workspace**（主工作区），并在同一页面配置其外部渠道绑定目标。

点击 **Edit selected Preset** 会直接跳转到所选预设的编辑页面；在那里做出的修改会对所有引用该预设的身份后续新发起的工作生效，而已受理的在途工作继续保留启动时捕获的配置。Bot 编辑表单本身不设独立的提示词、模型或工具开关，列表页显示的模型名与工具数量仅是其当前生效配置的只读投影。

所有 Bot 的主会话始终固定关闭 Code mode。每个 Bot 自身的 **Subagent** 开关独立控制其当前会话、新建会话、恢复会话及分支会话后续收到的新输入，不受主智能体全局默认开关或 Web 会话按钮的影响。关闭 Subagent 后，Bot 会直接在主会话中亲自执行工具并等待结果返回；此前已派发在途的子工作器仍可正常跑完并汇报结果，它们启动时捕获的工具集（包括子工作器自身的 Code mode）保持不变。

欢迎语（Introduction）是随 Bot 存储的静态说明文本：默认模式由名称与描述自动拼成，自定义模式使用你填写的文本，选择 None 则不展示。修改欢迎语不会发送聊天消息，也不会触发模型调用。

主智能体所使用的预设在 **Settings › Agent Presets › Default Presets** 中指定；全局初始模型与有序回退列表则在 **Settings › Defaults** 中维护。主智能体没有单独的内置提示词覆盖编辑器。

如果某个 Bot 解析不出任何有效可用模型，列表会将其标记为 **No model** 且无法响应请求，请编辑其关联预设或全局默认模型以补齐配置。模型故障恢复严格遵循该次执行捕获的有序候选列表与约束条件，全局初始模型不会被隐式追加为兜底候选。由插件托管创建的特殊 Agent 会标记为 **Plugin**，遵循对应插件自身的工作流。

## 复制或移除 Bot {#duplicate-or-remove-a-bot}

点击 **Duplicate** 会创建一个全新的持久身份，沿用原 Bot 的预设引用、欢迎语配置与 Subagent 开关，由你为其指定新的唯一名称与用途定位；复制操作不会拷贝任何记忆、会话历史、主工作区、Telegram 凭据或聊天目标绑定。

点击 **Remove bot** 在二次确认后会停止该 Bot 正在运行的工作：其历史会话依然可读但无法再继续对话，其唯一标识名称也会保持保留状态不再复用；所关联的预设本身不受影响。主智能体无法在此处移除。配置的导入与导出归属于[预设（Presets）](agent-presets.md#import-and-export)，因此导入外部配置文件绝不会自动创建或覆盖任何 Bot 身份。

## 用途定位与记忆边界 {#purpose-and-memory}

仅供你本人日常使用的 Bot 请选择 **Personal**；需要接待获准外部访客或群成员的 Bot 请选择 **External requests**。这里的用途定位与工作区的 Public/Private 通信策略各司其职：用途定位限制该 Bot 自身能访问哪些工具与数据，而通信策略控制哪些其他 Agent 可以向它发消息。

对外服务的外部 Bot（External requests）仅可读写 `conversation/` 与 `speaker/` 记忆、只读访问 `workspace/` 共享知识库；它完全无法访问 Agent 私有记忆、人类所有者的个人记忆、主人画像（persona）以及常规的本机 Local 环境文件/Shell 工具。它可以使用主人名下经预设选中的 MCP 连接（含通过 `rho.mcp` 提供的工具），其会话检索工具与历史可见范围严格限制在当前会话及其派生的子代会话树之内。它通过已发布的子智能体角色派生子任务时，相同的外部用途安全边界会自动传递并强制约束每一个子代。在满足工作区访问权限与通信策略的前提下，它可以通过消息工具指定精确 UUID 给自己或同一 rho 实例下符合条件的其他外部 Bot 发送对等消息；显式建立的双边会话通信链接（ConversationLink）同样允许向固定对端发送普通消息，但绝不授予读取对端历史、访问对端记忆或派发跟踪请求的权限。

外部 Bot 完整保留基于规则的审批阶段以及所有匹配的 **deny** 与 **ask** 规则：当审批模式设为 **ask** 时，每一次选中的 MCP 工具调用都必须人工批准（任何 allow 规则均不能绕过该要求）；设为 **rules** 时，编写的 allow 规则在满足参数与来源约束的前提下对选中的 MCP 可调用项生效；设为 **bypass** 时，除非命中 deny 或 ask 规则，选中的 MCP 调用可直接放行。通过 `rho approve --always` 创建的私人会话级免审授权绝不会被外部 Bot 或其子智能体继承。

群组 Bot 由群内所有获准成员共享同一个当前会话与对话历史，而新建/恢复会话等共享生命周期切换仅限该 Bot 的所有者操作。所有 Bot 均使用统一的发言人（Speaker）记忆隔离机制：`speaker/` 存放的是“当前这个 Bot 关于某一个具体自然人”的笔记——换一个自然人笔记彼此隔离，同一个自然人在另一个 Bot 那里也是完全独立的另一份笔记（私人 Bot 的所有者只是它最常接待的那位固定 Speaker）。子智能体任务会保留发起人归属审计信息，但不会自动读取该发言人或主人的长期笔记。

一旦创建为外部身份（External requests），后续无法降级改回私人（Personal）身份——如需私人版本，请点击 **Duplicate** 复制并赋予新名称后再选择 Personal（新副本拥有全新身份，仅保留预设引用、欢迎语与 Subagent 开关，不带任何旧记忆、历史、工作区或渠道绑定）。反过来，私人 Bot 可以收紧改为外部身份：此后新发起的工作立即适用受限外部策略，而已受理的在途工作继续按原捕获策略跑完。

## 命令行管理 {#commands}

```sh
rho agents                     # 列出所有持久化 Bot 及其当前生效的模型
rho agents duplicate reviewer personal-reviewer owner
rho agents rm reviewer         # 停止并移除该 Bot；其名称保持保留不再复用
rho bots current reviewer      # 查看其当前会话（若尚不存在则自动创建）
rho bots new reviewer          # 在其主工作区创建并切换到新会话
rho bots history reviewer      # 列出历史会话 UUID 及其记录的原始工作区 UUID
rho bots history reviewer --after CURSOR --limit 20
rho bots resume reviewer CONVERSATION_ID --workspace WORKSPACE_ID
```

命令中的 Bot 选择器支持直接填写名称、`@handle` 句柄或公开 UUID。在首次打开某个 Bot 的会话前，请先在其设置中保存好主工作区（Home Workspace）。执行 `resume` 恢复旧会话时，即使该 Bot 后来更换过主工作区，也请传入 `history` 输出行中记录的原工作区 UUID。新建（`new`）与恢复（`resume`）均不会中断原会话中已受理的运行中工作；归档细节见[Bot 会话](conversations.md#bot-conversations)。

每一条会话切换命令在实际发出请求前都会先打印一个操作标识（operation ID）。如果命令中途被中断或结果不明，可携带 `--operation-id ID` 重新执行同一条命令：复用该标识不会重复触发第二次切换；若期间已有另一条命令切到了别的会话，输出会同时展示该次操作原本选中的会话与当前最新生效的会话。`history` 子命令为纯只读查询。

由插件注册提供的特殊 Agent 由对应插件自行管理，Bot 编辑器不会修改它们。

## 发布与使用子智能体角色 {#publish-and-use-subagent-roles}

打开 **Settings › Subagent roles**，初始内置 **worker**、**planner**、**explorer** 与 **reviewer** 四个角色。每条角色发布记录都指向一份已有的预设，并附上供父智能体挑选时参考的角色名称与职责说明。点击 **Edit Preset** 会打开底层共享预设（角色编辑器本身不维护第二套提示词、模型或工具配置）。取消发布（Unpublish）会将该角色从未来的委托目录中移除，但不会删除底层预设，也不会打断已受理的在途子任务。

主智能体与 Bot 在派生子任务时会明确指定具体角色：常规执行任务通常使用 **worker**；代码写完后的独立审查则另起一个 **reviewer** 任务，并在任务简报（brief）中附上实现结果与相关证据。主智能体与持久化 Bot 自身不能作为 `spawn` 的派生目标（即使直接传入其 UUID 或 `@handle` 也会被拒绝）。

子智能体（Subagent）会携带任务简报与所选角色的冻结配置启动一个独立的子会话（child Conversation）。它沿用调用方的成员身份运行，不会新建额外的账户用户。子智能体的记忆严格局限在该子会话自身内部，其会话类工具的可见范围也仅限该子会话及其后代；它不会自动继承父会话的完整聊天记录，也不会自动读取主人或发言人的长期笔记——因此请在派发任务简报时显式提供所需的全部背景上下文。在不超过所属 Bot 用途安全上限的前提下，子角色可以选用与父智能体不同的本地工具子集；而 MCP 工具则严格继承直接父任务已捕获的选择，子角色预设只能在此基础上做减法关闭更多连接或工具，无论是子角色自身还是更深层的嵌套子智能体都无法恢复已被直接父任务排除的 MCP 工具。发布子角色不会凭空增加任何外部连接权限。

在子角色模型策略上，**Follow the delegator** 会直接捕获发起委托那一轮任务当前实际使用的模型（包括已经触发完成的回退切换结果）；**Use the Preset's initial model** 则选用该角色预设自身解析出的默认模型。单次委托调用时若显式指定了特定模型，则优先覆盖上述两项默认策略（且不会修改原预设文件）；角色的故障回退列表依然保持独立。子会话创建后，后续向该子会话继续发送未显式指定模型的消息时，将沿用子会话自己当前的模型与已捕获配置；即使父会话后来发生分支（Fork）或执行明细被清理，子会话的这些默认状态依然稳固保留。

## 消息发送、任务请求与停止控制 {#messages-requests-and-stopping-work}

跨会话协作时，`send_message` 用于发送普通单向消息，`request` 用于派发需要跟踪正式交付结果的委托任务。收到的跨会话消息或请求在对话界面中会与你本人的发言明确区分展示；后续与同一个子工作器的补充交流不会覆盖最初那笔委托任务的正式交付结果。

打开右侧面板的 **Background tasks** 可集中查看运行中的委托任务与活跃的跨会话通信链接。点击 **Close communication** 会关闭该条双边链接上的普通消息投递通道，但不会阻止直接寻址的 `request` 调用，也不会停止任一端会话的运行，此前已受理的请求仍正常保留其原始结果。点击单个任务旁的 **Stop** 仅取消原 Run 上的那一条任务分支；点击某个子智能体旁的 **Stop** 会停止整个对应的子会话；点击 **Stop all work** 则停止当前打开会话内的所有工作。这几项控制操作的作用范围彼此独立——关闭通信链接绝不会停止任一端会话。

## 读取运行中子任务进度 {#read-work-in-progress}

当某个 Bot 或子智能体仍在后台忙碌时，智能体可以随时非阻塞地检视该可读会话的实时进展：`status` 工具报告目标会话是否正忙；`session_read` 读取其对话上下文，当传入 `include_execution: true` 时还会一并返回当前正在运行的执行状态、已落盘的中间思考/回复文本以及各工具输出预览（包括尚未跑完的长耗时工具）：

```json
{"session_id":"<worker conversation UUID>","include_execution":true,"limit":1}
```

其中的子会话 UUID 来自 `spawn` 的返回值。默认检视最新返回的轮次；传入 `around_turn_id` 可锚定特定轮次并支持翻页查阅更早的模型轮次。稍后再次调用即可观察到最新落盘的进展，整个读取过程既不会打断子工作器，也不会阻塞等待它结束。Bot 若要使用此能力，需在所选预设工具集中包含 `session_read`，且依然受常规的工作区与会话访问权限约束（外部 Bot 的读取范围始终限制在当前会话及其子代树之内）。

这种实时进度读取不同于 Side 侧边分支创建时的静态冻结快照：它提供的是已持久化进展的有界预览（支持按模型轮次分页），而毫秒级实时 Token 流依然通过既有事件流推送。关于体积上限、重新生成候选以及执行明细保留期的完整规范，请参阅[会话历史搜索与进度参考](../reference/agent-api/conversation-history.md#include-execution-progress)。

## 内核与产品边界 {#where-this-comes-from}

命名 Agent（Named Agent）是 Nexus 内核提供的通用身份资源（详见[命名 Agent 参考](../reference/agent-api/profile-agents.md)）；而主智能体（Main Agent）、Bot 与预设（Preset）的产品形态划分则由 rho 定义并负责编译为标准的 Nexus Agent 配置声明，底层的身份归属、任务执行、记忆存储与权限裁决始终由 Nexus 权威掌控。
