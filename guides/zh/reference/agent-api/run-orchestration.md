---
title: "Run 编排工具"
description: "模型用于创建分支、等待结果、向人类提问、派生子会话与发送消息的内核编排工具，以及并行的 Agent 侧代码编排路径。"
---

# Run 编排工具

Run 内部的工作如何动态生长：模型调用以创建分支、等待结果、向人类提问、派生子会话及向对端发送消息的内核工具，以及并行的、从外部编写同类工作的 Agent 侧代码路径。客户端编写工作所用的步骤语法以及执行它的轮次驱动器见[运行（Runs）](runs.md)页面。

## Agent 侧代码编排路径 {#the-agent-side-code-path}

Agent 可以使用[任务级子操作 API](executor-operations.md) 在 Nexus 外部实现代码编写与求值。内核接收子操作与原子步骤批次，按持久化的确定性顺序观测真实任务结果，并发布当前执行中工具的最终结果。这些能力同样服务于不执行代码的普通客户端。

每一个常规由外部认领的 `ToolTask` 均可在其冻结的执行上下文内调用这些子操作。其存活的处理函数（handler）在等待子任务期间保留原认领凭证并按常规续期截止时间；让出本地并发槽位不会结束该工具执行。Nexus 本身不包含程序解释器或回退运行时。源代码语法、语言绑定、提示词与模型适配完全由 Agent 自行掌控。rho 的 `code` 扩展即提供了这样一种运行时，其工具调用、模型请求与等待操作均走同一套持久化子操作接口。丢失的处理器进程或虚拟机不会通过重放源码来重建；已中断的外部连接或会话只能通过对应外部协议自身的重连语义恢复。

挂载的子任务结果严格收敛在父工具最终结果边界之内。显式后台操作会将工作移交给既有的 `lifetime` / `wake` 机制管理。受控替换仅接受调用方尚未启动的工作，绝不改写已完成的副作用，也不允许对任务图作任意篡改。

## 九个编排工具 {#the-nine-tools}

Agent 可在其配置声明中选用的九个内核编排工具发布为 `Nexus::Tools::DELEGATE_TASK`、`::WAIT`、`::ASK`、`::SPAWN`、`::SEND`、`::REQUEST`、`::LINKS`、`::STATUS` 与 `::CANCEL`（规范名为 `nexus.graph.{delegate_task,wait}`、`nexus.human.ask`、`nexus.conversation.{spawn,send,request,links,status,cancel}`；传输名为 `delegate_task`、`wait`、`ask`、`spawn`、`send`、`request`、`links`、`status`、`cancel`）。每个工具本质上都是既有内核入口之上的轻量适配器——对应共享的任务追加入口（降级展开与依赖拼接）、会话创建入口、统一的输入队列入口以及会话停止入口。目录中发布的描述文本为未设别名时的标准渲染稿；当 Agent 档案配置了工具别名（如 `Agent`、`spawn_agent`、`AskUserQuestion`——见[当前成员档案（Profile）](profile.md)）时，内核会在声明阶段将描述文本中提及的工具名重绘为该档案的别名，而模型以别名发起的调用在落库时仍使用下述内核传输名，并在旁侧的 `tool_alias` 字段记录当时调用的别名。

### delegate_task {#delegate-task}

`delegate_task({prompt, model?, wait?, lifetime?, wake?, tools?})` —— 将一项有界任务交给拥有**空白上下文**的新智能体分支执行。内核会在该工具调用下放置**一个**模型步骤 `<call>-model-1`：标记为 `branch`、失败策略为 `absorb`，继承当前轮次的请求配置面（生成选项、系统指令、压缩策略）及其工具集，并在传入 `tools` 时进一步收窄至指定子集。只要 `delegate_task`（以其原名或别名）仍在声明集合内，分支内便可继续嵌套委派；显式工具收窄可将其移除，未声明的调用仍会被拒绝。嵌套任务保持相同的结果归属与 Stop 所有权，内核不设嵌套深度硬上限。

省略 `model` 或传空字符串时，继承发起调用轮次所配置的谱系模型；显式指定 `provider/model` 则仅将该分支切换到目标模型及其默认推理设置，既不改变父轮次后续模型，也不改动任何 Agent 档案。若显式选择的模型不可用，会在该工具调用结果中直接返回 `model_not_authorized` 错误，绝不会静默回退继承其他模型。自动故障恢复遵循该次执行已捕获的有序候选模型列表及模型/供应商约束（见[模型选择与恢复](models.md#model-selection-and-recovery)）。显式指定模型的分支在其结果信封中会标明所请求的模型以及最终拥有结果的轮次实际使用的模型（若该轮次从未启动供应商调用则记为 `not started`），涵盖回退切换后的模型以及归属于声明轮次的工具结果（工具自身仍保留其调用身份）。任务读取视图中的 `model` 字段与模型切换事件同样保留模型选择记录。

默认采用后台分离模式（detached）：该模型步骤以 `detached` 放置，不挂载读取边也不推进主线头；主线延续轮次继续向前运行，工具调用立即返回后台启动回执（``Task r3t1 started in the background. Its <task_result task="r3t1"> reaches you in a later message that is not from the person …``），最终回答稍后按生命周期投递——`turn` 生命周期通过 Run 内唤醒（wake）在本轮交付，`conversation` 生命周期则在主回复定稿后作为内核回执邮件（kernel mail）投递（即使后台任务提前完成也是如此）。`lifetime: "turn"` 要求在最终回复交付前必须拿到该分支结果并经过延续轮次综合；省略 `lifetime` 时继承调用方上下文，但不会改变是否立即同步等待。

传入 `wait: true` 会将该分支拼接在当前轮次的延续轮次之下，延续轮次会等待该分支并读取其输出；随着分支自身不断扩展出更多轮次，挂载转发（attach forwarding）会将依赖边持续推进到分支最前沿，并在组装请求时将分支的最终输出渲染为该工具调用的配对结果（工具行本身存储的结果仅写 `Task r3t1 started.`）。同一条模型消息中发起的多个 `wait: true` 调用会并发运行，并严格按调用顺序返回答案。模型读回的任务标识始终是**工具调用本身**的 key（如 `r3t1`），分支内部的节点均命名在该前缀之下。参数校验拒绝均作为该工具调用的错误信封返回，绝不会直接令模型轮次失败：例如 `prompt is empty. …`、`wait must be true or false.`、`tools: "browse" is not one of your tools. You have: …`。延续轮次会读取主线、每一个工具调用以及每一个同步等待的分支，该读取列表受请求卫生上限约束（单条消息中超过 256 个同步等待调用会触发 `too_many_reads`——连同主线在内共 257 个读取源，即 `Tasks::Compile` 的内核请求上限，并非整次 Run 的总任务上限）。

### wait {#wait}

`wait({task, run_public_id?, timeout_ms?})` —— 当先前已启动工作的答案成为后续推进的必需条件时，按需观测其结果。`delegate_task` 与 `spawn` 的启动回执中均包含 `Task reference: run_public_id="<UUID>", task="<key>"`，以便后续轮次精准定位原执行记录。省略 `run_public_id` 默认指向当前 Run。观测目标仅限当前 Run 或同一会话内的其他执行记录；独立 Run 只能观测自身。

该工具会在当前延续轮次下放置一个有限时长的 `await_task`，其他分支的工作照常推进。若目标的逻辑工作已经完成，等待会立即就绪；否则观测会一直追踪目标的最终逻辑产出，包括模型工具扩展轮次、拥有子操作的父工具最终结果，以及竞速分支（race）的胜出选择（若竞速失败，则为部分胜出结果外加失败信息）。对于 `spawn`，唯有已成功完成且启动回执非错误的调用才会继续追踪原请求在子会话中的首轮回复，哪怕子会话此后又启动了后续工作也不受影响；其余 `spawn` 结果均按常规任务结果投影（例如执行前被拒绝或被取消的 `spawn` 保留其失败或已取消结果）。对普通 `send` 调用执行 `wait` 只会观测其派发确认回执，而不会等待对端未来的回复。重复对同一目标调用 `wait` 会再次读取其结果，既不会重新启动工作，也不会消费或移除队列中待投递的结果邮件；目标原有的 `wake` 唤醒策略依然独立生效。

等待超时或取消仅终止本次等待本身：延续轮次收到一条错误结果，而被观测的目标工作仍可继续运行直至完成。如果目标记录在观测期间被清理回收，观测任务将以 `is_error: true`、`structured_content.status: "unavailable"` 与 `structured_content.error.key: "wait_target_not_found"` 结算。成员在步骤中编写的 `wait` 叶节点与任务级 `wait` 子操作暴露的是完全相同的底层机制。

在 `delegate_task` 或 `spawn` 上设置 `wake: "passive"` 可使迟到的后台结果静默记入会话历史，而不触发新的模型回复。该设置不会禁用显式 `wait`，也不会免除 `turn` 生命周期结果在交付前必需的综合步骤。在 `spawn` 上，`wake: "passive"` 仅控制原请求返回父会话的回执邮件策略，不会改变子会话接收任务简报的方式，也不会改写子会话自身的默认任务策略。

### ask {#ask}

`ask({prompt, options?, multi?, fields?})` —— 向人类成员提出一个问题，并将候选项或结构化类型字段作为**数据**附在旁侧。内核在该调用下放置**一个**等待任务 `<call>-ask-1`：无令牌（凭工作区写入权限直接通过不含令牌的 `POST …/resolution` 作答）、过期策略为 `halt`、单次挂起最长 24 小时，同时 Run 发出 `awaiting_human` 关注通知点名该任务，延续轮次随之挂起等待。

位于后台分离分支内部的提问仅挂起该分支自身的延续轮次：若生命周期为 `turn`，它同时会阻断最终回复交付；若生命周期为 `conversation`，已完成的前台回复仍可先行结束。该待答关注项始终保留在原发起 Run 上，即便会话已经开启了新的后续轮次，调用方仍可通过同一个任务解决入口回答它。独立 Run 则始终等待其全部工作结束。

所有入口统一只认同一个字段名——模型工具 `ask({prompt})`、任务级 `ask` 子操作以及追加步骤入口的 `{"ask": {"prompt"}}`——因此传入 `question:` 会直接拒绝并提示修正写法：`question is not a parameter; the fields are prompt, options, multi and fields.`；非字符串元素的 `options` 或非布尔值的 `multi` 同样会返回明确的错误说明句（`fields` 用于声明结构化的文本、数值、布尔或单选/多选字段）。选项保存在该 `await_task` 行上，每次读取该任务时都会展示给人类用户；模型最终读到的 `<answer>` 则是用户提交的原始文本，不做改写。

### spawn {#spawn}

`spawn({prompt, declaration?, agent?, label?, wait?, lifetime?, wake?, model?, model_selection?, fallback_models?, default_runner_executor_public_id?})` 在当前 Run 所属会话之下创建一个持久化的子会话（child Conversation）。归档与删除沿子智能体树级联；Stop 则严格追踪每个请求的原发起执行链（[会话（Conversations）](conversations.md)）。首条输入包含 `prompt`，其 `origin` 为 `agent`，并记录发起派生的 Agent 及父会话的 `sender_conversation_public_id`。

已捕获的[委派目录（delegation catalog）](profile-configuration.md#delegation-catalog)决定了该调用接受哪种目标选择器：

- 当存在委派目录时，必须通过 `declaration` 指定目录中的一个已捕获条目，且拒绝传入 `agent`；空目录表示不允许派生任何目标。子会话保留调用方的回答主体身份，并直接拥有所选的 Agent 配置快照，不会创建新的 Agent 身份或凭据。rho 正是通过这种方式发布其子智能体角色（Subagent roles）。
- 当委派目录为 `null` 时，必须省略 `declaration`。此时可通过 `agent` 按 `@handle` 或公开 UUID 选择合资格的回答方 Agent，省略则默认使用调用方自身的回答 Agent；子会话使用目标 Agent 当前生效的常驻配置声明。注意 `agent` 选择的是由谁作答，而其他会话工具上的 `to` 选择的是既有会话。

对于基于配置声明派生的子会话（declared child），显式传入 `model` 或 `model_selection` 会覆盖目录条目的模型策略；未显式传入时，`model_mode: caller` 会捕获发起派生那一轮实际使用的模型（包括故障恢复切换后的模型），`default` 则使用该目录条目配置的默认模型。`fallback_models` 会整表替换条目的有序回退列表，`[]` 表示禁用回退。子会话在后续工作中会一直保留这些默认值与选择约束，父会话或委派目录此后的变更不会改变已建子会话的目标配置。详见[模型选择与恢复](models.md#model-selection-and-recovery)。

对于基于身份派生的子会话（identity-based spawn），`model` 以目标模型的默认推理参数指定具体的 `provider/model`。不可用的模型选择会以 `model_not_authorized` 拒绝并附上解析原因。未传 `model` 时，任务简报携带调用轮次所配置的模型（若非模型轮次发起则携带该 Run 当前的主回复模型选择）；目标回答方若声明了自身的默认模型，则按常规[回答引擎优先级](conversations.md)优先采用其默认模型。该路径不会继承调用方的工具名收窄列表或审批收紧规则，均以目标回答方自身的声明为准。

内核不限制派生树深度或扇出宽度。子会话复制父会话的访问控制载体（将显式条目与父会话派生的创建者/回答者完整权限物化合并，再隐去子会话自身的创建者/回答者对）、计费主体对以及调用方已冻结的默认 Runner。显式传入 `default_runner_executor_public_id` 可替换该默认 Runner，传 `null` 则清空；所选 Runner 必须对子会话回答方合资格，否则 `spawn` 拒绝执行。记忆上下文继承发起执行的记忆绑定与发言人（Speaker）主体，并按所选角色声明或回答方档案的记忆上限进一步收窄（rho 的角色声明将其收窄至仅限子会话自身的 `conversation/` 记忆）。任何获准访问的 `speaker/` 记忆行均归属该回答方与同一位发言人，绝不关联回答方的人类监护人。继承的 `subtree` 会话触达范围同样限制在该子会话及其后代以内（见[命名记忆绑定](conversation-memory.md#named-bindings)与[记忆上限与会话触达范围](profile-configuration.md#memory-limits-and-conversation-reach)）。

子会话直接挂载在会话树下而非任务分支下，因此 `spawn` 工具调用本身会立即完成。默认后台分离模式下，该调用返回 `"Spawned conversation <id>, answered by @handle, in the background …"`；在 `conversation` 生命周期下，子会话的首轮回复稍后作为内核回执邮件送达父会话——在非人类发送的消息中呈现为 `<task_result task="r3t1" status="…" conversation="<child id>">`。若设置 `wait: true`，内核会在当前延续轮次下挂起**一个**等待节点 `<call>-spawn-1`：由**内核持有**（带内部令牌、状态为 `dispatched`、不进入任何外部收件箱、绝不作为人类待答问题广播——零新增状态枚举），采用默认时钟（1 小时，单次挂起上限截断为 24 小时）与过期 `absorb` 策略；子会话首轮回复完成时即结算该等待节点，并按上述派生信封格式渲染为**该调用的配对结果**；若等待超时或仅取消了该即时等待节点，则执行**分离并通知（detach + notify）**——等待节点以 `timed_out | canceled` 结束，延续轮次读到 `"(still running; its reply reaches you later as a message that is not from the person)"`，而子会话本身毫发无损地继续运行，其最终报告按所选生命周期投递（`turn` 生命周期在当前 Run 内消费，`conversation` 生命周期走内核邮件路径）。

`label` 为子会话赋予可读短标签（匹配 `[a-z0-9][a-z0-9_-]*`，长度 ≤ 64，自动归一化为小写，同一父会话的直接子会话间唯一），辅助公开 UUID 使用（传输层仍以公开 UUID 为唯一权威标识）。校验拒绝均作为该工具调用的错误信封返回：`prompt is empty. …`、`wait must be true or false.`、`label must be …`、`agent: "…" names no member of this account. The agents are: …`（底层错误码 `principal_unknown`）、`agent: … cannot answer a conversation here …`、标签已被占用、从侧边会话（Side conversation）发起派生，以及在独立 Run 中调用（`spawn needs a conversation: this run has none.`）。该调用在独立后台作业（`Runs::ConversationToolJob`，所有会话类编排动作共用的作业）中执行。完成追踪任务（completion Task）与可选即时等待节点会在发布子会话首条 Input 之前先行就绪。当设置 `establish_link: true` 时，子会话、双向会话链接与首条 Input 在同一事务内原子发布；双方 Agent 必须均允许彼此通信，任一侧拒绝则不会残留子会话、链接或初始请求。不带链接的常规 `spawn` 保留其可恢复的子会话创建流程。无论哪种生命周期，每次 `spawn` 都拥有一个绑定原初始 Input 身份的完成追踪任务，供短效传输回执过期后的作业重试安全收敛。

#### 轮次生命周期（turn-lifetime）的 spawn {#a-turn-lifetime-spawn}

当 `lifetime: "turn"` 时，`spawn` 会创建一个后台分离的 `delegation_task` 来持有原初始请求的完成义务，独立于即时 `wait` 节点阻断父轮次的最终交付。子会话的初始执行自动继承 `turn` 生命周期；其内部显式声明为跨轮次（`conversation`）的工作可在向父会话汇报完成后继续运行。汇报结果严格绑定原初始执行，哪怕子会话随后发生重新生成、人工编辑、权限隐藏或收到后续新请求而改变了界面展示的回答也不受影响。处于可修复挂起态（held）的子会话继续保持未结义务；若人工编辑替换了挂起中的回答，原执行会被停止并向父轮次返回非成功结果，而新替换的回答不受触动。

若已发布的初始请求简报在开始执行前被删除，则以 `delegation_abandoned` 结算。启动被拒会同时结算该完成追踪任务与任何即时等待节点。当子会话报告到达时，若即时等待节点仍处于打开状态，即时等待与完成追踪任务会一并结算，延续轮次只读取一份报告；若即时等待此前已提前结束，则保留其超时/取消结果，再由 Run 内的后续延续轮次消费该报告一次，绝不会在下一轮重复发送内核邮件。该完成追踪任务不可手工编写、不可从外部调用解决接口、也不可直接重试；如需修复，请直接修复子会话中的实际任务，或显式发起新的请求。取消该完成追踪任务仅停止尚未消费的原初始输入或原执行及其未结的 `turn` 级下属委派，子会话中后续独立的活动不在该停止范围内。一旦报告交付完成，该完成追踪任务的义务即告解除。但对整个父 Run 或父会话执行 Stop 仍会取消源自该初始请求的一切未完成工作（包括剩余后台工作与尚未投递的结果），而子会话中后续独立的请求依然存活。

#### 会话生命周期（conversation-lifetime）的 spawn {#a-conversation-lifetime-spawn}

完成追踪任务持续观测原初始 Input、Turn、Variant 与 Run，故障恢复采用有界的完成前沿扫描，因此单次唤醒丢失不会遗漏回报义务。若即时 `await` 仍处于打开状态，由它一次性消费该完成结果；若即时 `await` 已过期或被取消，未读的完成结果会在请求方当前轮次回复定稿之后转化为内核回执邮件投递。同一份完成结果绝不会被即时 `await` 与自动邮件重复消费两次。

回执邮件携带 `origin: child`，以子会话 UUID 作为发送方，并附带原 `spawn` 或 `request` 调用的任务 key。邮件投递沿用请求方的创建者与回答者、模型选择约束、审批收紧规则，以及原种子工具集与当前声明工具集的交集。`wake: "passive"` 仅将结果记入会话历史而不启动模型。后续显式发起的 `request` 各自拥有独立的完成追踪与邮件策略；普通 `send` 则两者皆无。

自动结果邮件保留原发起执行的有序 `fallback_models` 与 `model_selection` 约束，不会额外回退到接收方当前的默认模型。即便回答方档案未声明任何工具，邮件触发的轮次仍通过 Run 驱动执行。自动恢复覆盖整个邮件 Run 的主回复路径，但不跨独立指定模型的分支。若候选全部耗尽，该邮件 Run 会挂起在 `needs_attention`，完整保留收到的提示词与失败任务。显式任务重试会在所选模型上发起一次全新的有界调用，同时保留已消耗的自动回退历史与原执行截止时间。恢复与所有权细则见[模型选择与恢复](models.md#model-selection-and-recovery)及[结果回传机制](../../build/orchestration.md#how-results-come-back)。

如果种子请求推迟到重试时才首次组装，隐式历史窗口溢出将以 `history_exceeds_fit` 挂起，而不会静默丢弃会话历史；此时可换用更大窗口的模型重试，或显式配置模板历史预算（延迟组装不会自动发起会话级摘要）。200 轮候选历史窗口上限则不属于溢出——重试不会改变历史轮数——因此该请求会直接发送最新的 200 轮窗口，并记录一条 `context_trimmed` 事件。

只要源执行未被 Stop，`spawn` 就始终负有回传原初始简报结果的义务。后续显式发起的 `request` 拥有各自独立的完成任务与回执邮件策略；停止较早的源执行不会压制后续独立的请求。普通 `send` 不产生正式结果义务，人类成员在子会话中直接进行的对话也绝不会被自动转发回父会话。唯有原初始简报的回答能够结算 `spawn` 的即时 `await`。静默邮件（`passive`）不携带模型选择或模型回退配置。若即时 `await` 已追加但尚未完成挂起落库，初始回复的转发会顺延至下一轮调度遍次，避免把回复提前发成邮件而令随后的 `await` 白白超时。若回复在 `await` 截止时间已过、但超时清扫尚未运行之前到达，转发逻辑会先将该 `await` 置为过期，再照常把回复作为邮件投递。等待过期本身不等于已投递回复；已通过即时 `await` 交付过的回复绝不会被后续转发重试再次投递。

### send、request、status 与 cancel {#send-request-status-and-cancel}

`send({to?, agent?, link_public_id?, message, delivery_mode?, expected_steering_run_public_id?, on_target_end?, deliver_in?, deliver_at?})` 向目标会话入队一条普通消息。`request({to, agent?, prompt, model?, lifetime?, wake?, wait?, deliver_in?, deliver_at?})` 向目标会话发起带有独立可读完成追踪任务（completion Task）的工作请求。`status({to})` 与 `cancel({to})` 遵循既有的会话访问权限规则。

#### 寻址规则 {#addressing}

`to` 为子会话短标签（label）或会话公开 UUID，统一经由成员平面读取漏斗解析。未知或对调用方隐藏的地址拒绝并返回 `unknown_conversation`；侧边会话拒绝并返回 `side_conversation`；对于 `send`、`request` 与 `cancel`，祖先会话拒绝并返回 `ancestor_conversation`（`status` 允许读取祖先会话）。向正在同步等待当前子会话的父会话调用 `send` 会拒绝并返回 `parent_waiting`。通过 `request` 向调用方自身所在会话发起工作请求会以 `request_target_self` 拒绝，但向自身会话调用 `send` 发送普通消息是允许的。

`agent` 按 `@handle` 或公开 UUID 指定接收方 Agent，省略时默认选用目标会话当前的默认回答方。直接寻址的 `send` 与 `request` 要求发送方对目标会话具备完整写入权限、目标回答方合资格，且目标回答方在工作区消息策略中允许接收该发送方的联络。未知 Agent 返回 `principal_unknown`；不合资格的回答方返回 `answerer_not_eligible`。归档状态、输入队列容量上限与会话触达范围（reach）约束同样照常生效。

除了使用 `to` 与 `agent` 直接寻址外，`send` 也可以通过 `link_public_id` 指定一条已建立的[会话通信链接](conversation-links.md)。发起调用的 Run 实际所在的会话与回答 Agent 必须匹配该链接的本地端点，对端端点即决定目标会话与接收 Agent。通信链接仅授予普通消息投递权，不授予对端历史、状态查询、`request` 或 `cancel` 权限。已关闭的链接以 `conversation_link_closed` 拒绝。

#### 普通消息 {#ordinary-messages}

`send` 默认使用 `delivery_mode: "queue"`。若选择 `steer` 或 `steer_now`，必须传入 `expected_steering_run_public_id` 指明精确的目标接收 Run；缺失时拒绝并返回 `steering_target_required`，目标已变更时拒绝并返回 `steering_target_changed`。在 `queue` 投递模式下传入介入目标守卫字段则会以 `steering_guard_requires_steer` 拒绝。显式设置 `on_target_end: "queue"` 可允许目标结束时回退为排队消息，默认值为 `"discard"`。回退发生时保留同一个 Input UUID、原请求的投递模式与目标守卫记录，同时对外暴露实际生效的 `delivery_mode: "queue"` 与 `fallback_reason`。源执行被 Stop 或通信链接关闭仍会丢弃尚未消费的消息。已归档会话允许对仍在运行的目标工作执行精确介入（steer），但拒绝任何会启动新工作的排队回退。

`send` 不接受旧式布尔值 `steer`、`model` 或 `wake` 字段，传入这些字段会以 `unsupported_send_field` 拒绝。`deliver_in` 与 `deliver_at` 遵循[会话输入时钟规则](conversation-inputs.md)，且不能用于定时延迟介入（steer）。已接受调用的作业重试会保留最初计算出的投递截止时间。

生成的 Input 保留发送方 Agent、源会话、源 Run 与源 Task 归属标记。在被消费之前，它始终受源执行 Stop 管辖；一旦被接收方消费，即转化为归接收方所有的处理工作，采用接收方自己的模型与记忆选择，此后源执行再发生 Stop 也不会取消该处理过程。无论接收方是否为子会话，`send` 都不会创建完成追踪义务。

该调用的 `structured_content` 与 JSON 文本返回 `input_public_id`、`conversation_public_id`、`answering_user_public_id`、可空 `link_public_id`、`delivery_mode`、`requested_delivery_mode`、可空 `expected_steering_run_public_id`、可空 `fallback_reason`、可空 `deliver_at` 以及 `state`。Input 发布与该回执在同一事务内原子提交。即便托管的 24 小时幂等回执过期，已完成的任务重试也绝不会重复创建第二条 Input。Input 与 Turn 读取视图均暴露 `communication_kind` 与 `link_public_id`；普通消息的 `communication_kind` 为 `"message"`。

#### 请求与精确结果 {#requests-and-exact-results}

`request` 通过同一个 Input 入口入队一条 `communication_kind: "request"` 的输入。其 `model`、`lifetime`、`wake` 与有限时长 `wait` 遵循既有的委派规则。`turn` 生命周期的完成结果必须在父轮次最终回复交付前完成综合；`conversation` 生命周期的完成结果则可在主回复结束后送达。取消目标工作方会向仍存活的请求方返回一条已取消结果，而不会把请求方自身一并 Stop。

接受回执包含 `input_public_id`、`conversation_public_id`、`answering_user_public_id`、`delivery_mode`、`deliver_at`、`state` 以及 `completion: {run_public_id, task_key}`。可通过既有的[任务资源接口](run-steps.md)读取该完成追踪任务：它精确观测原初始 Input 对应的 Turn 与执行过程，绝不会错读目标会话中后来的最新 Turn。其结构化结果标明 `input_public_id`、`turn_public_id`、`variant_public_id`、`run_public_id` 与 `status`（`completed`、`failed` 或 `canceled`）。对目标工作执行 Stop 会使完成追踪任务以错误键 `delegation_canceled` 及结构化状态 `canceled` 失败；直接取消完成追踪任务本身则会将其任务状态记为 `canceled`。同一目标会话上较早请求的迟到结果绝不会错误结算后来新发起的请求。

#### status {#status}

返回三项核心事实——`"conversation <id> — running|idle; queue: N waiting; answered by @handle."`——且仅当目标会话发来的消息正在调用方自己的输入队列中等待（当前运行中的轮次尚未结束，暂未消费）时追加第四项提示：`"1 message from it waits for you, delivered when you end your turn."`（多条时为 `"N messages … wait …"`）。每一项都是专为模型阅读设计的精简度量。

#### cancel {#cancel}

停止目标会话中所有现存的执行所有者（包括历史后台工作），随后按源 `run/task` 取消其派生的下游请求；但不会仅仅因为某个独立请求复用了同一个子会话而误杀它。鉴权要求发送方对目标会话拥有 `full` 权限。目标会话原本欠仍存活发送方的回复仍可带着已取消标记返回；若发送方自身也已被停止，则压制该回复。即便目标会话表面处于 `idle`，其名下仍可能有后台工作可被停止；唯有既无剩余源切断项也无活跃取消项的目标会话，才会返回“无可取消内容”。独立 Run 调用上述会话类编排工具会直接被拒绝。

## 结果信封 {#the-result-envelope}

统一由单一渲染器 `Runs::TaskResultEnvelope` 生成。模型轮次读取的每一个非配对结果源——显式读取的工具输出、等待任务的回答、分支的最终结论、唤醒投递的后台结果——都组装为**一条** `user` 角色消息：

```
<task_result task="r3t1" status="completed">
<prompt>Review app/models/user.rb for N+1 queries. Answer file:line …</prompt>
…the tip's text…
</task_result>

<task_result task="r1t0-probe" status="completed">
<call>bash {"command":"bin/probe bravo"}</call>
bravo: 200 OK (2s)
</task_result>
```

`task` 是模型视角所见的任务标识——对于扁平编排工具派生出的分支是**该工具调用本身**的 key，对于客户端编排步骤则是步骤自身的 key（如 `r1t0-summarize`），通过沿内核自动生成的无提示词延续轮次向前回溯至根节点求得；`status` 是该末端节点自身的状态（`completed | failed | canceled | skipped | timed_out | uncertain`）；`<prompt>` 截取初始任务简报的前 80 个字符，无简报时省略。工具结果末端用 `<call>` 替代 `<prompt>`——每个结果最多只会出现这两行之一：写出模型发起调用时使用的名称（使用别名的按别名写出）及其落库的参数 JSON（别名调用的参数按内核映射后的规范字段拼写），超出 200 字节处以 `…` 截断；客户端声明的名称按存储原样写出，若包含换行符则会跨行。模型步骤读取的每一份模型结果（无论是显式点名 `results` 还是后台唤醒投递）都带有各自的 `<prompt>` 与根节点 key，因此同时交给同一个步骤的两份结果可通过各自简报与编写顺序清晰区分。至于跨越——

### 跨任务操作所有者的边界 {#an-operation-owner-s-boundary}

跨越拥有子操作的父工具边界读取结果时，信封改为标明父工具自身的 key 并保留其 `<call>` 行：只有父工具正式发布的最终结果能够穿过这道边界，其内部子提示词、中间历史与中间结果一律不会外泄；而在同一操作边界内部读取兄弟节点的模型步骤则仍保留该兄弟节点的 `<prompt>`。持久化子操作观测记录携带的是类型化结果信封与精确任务坐标，而非这些面向模型的 XML 片段。

当模型步骤在 `results` 中点名一个竞速组（race）时，每个被选中的胜出末端各投递一次；若某个胜出者恰好就是当前模型步骤直接延续的前置主线轮次，则与在 `results` 中点名该主线轮次一样，其内容仅在重放的历史中出现一次，不会再重复渲染一份结果信封。

`ask` 的回答渲染为 `<answer task="…">…</answer>`，任务 key 的选取规则与上文一致。结果信封的渲染是**无条件的**：没有文本输出的任务会渲染为 `(task completed with no output)`；未能运行的任务则携带其错误键与详情——模型轮次声明读取的任何来源绝不会从请求中悄然消失。遭到供应商**拒绝（declined）**的模型步骤同样遵循此规则，绝不会留空：其详情是内核专门写给下游读取模型的说明句——写明哪个模型拒绝、供应商给出的分类、该步骤已失败、以及为何没有任何备选模型重新运行它——而绝不直接塞入供应商写给人类看的长篇解释（后者记录在轮次事件流上）；紧随其后的下一行则明确告知模型接下来可以怎么做：

```
<task_result task="r2t0-model-2" status="failed">
<prompt>Normalise the fetched output</prompt>
model_refused: anthropic/claude-opus-5-5 declined this step (cyber), so it failed with no output; @rho declares no fallback model, so nothing re-ran it
(the same request is likely refused again: continue without this result, or report that the provider refused it)
</task_result>
```

派生的子会话若其直接回复遭到供应商拒绝，无论通过委派任务结果、`spawn(wait: true)` 配对结果、`wait` 工具读取还是回执邮件传回父会话，均统一渲染为 `status="failed"`，正文为 `(the reply ended failed: <provider/model> declined it (<category>), so it has no text)` 外加相同的下一步建议行；该结果严格取自回答原初始请求的那份采样（若经过自动回退重问，则取回答方的 `fallback` 采样），且绝不会在该采样的收敛器做出最终裁定前提前读取。

上下文压缩摘要不属于任务投递，而是作为纯文本素材直接拼入请求。信封包装仅存在于封存请求的字节流中，绝不是单独落库的字段。提示词摘要、工具调用摘要与结果正文统一经过所有内核信封共用的窄化转义器处理：仅将 `</task_result`、`</message`、`<task_result ` 与 `<message ` 开头的 `<` 转义为 `&lt;`——确保任何任务输出都无法提前闭合外层信封或伪造新信封，而正文中的 `&`、其余所有 `<` 以及代码片段均保持原样不变。
