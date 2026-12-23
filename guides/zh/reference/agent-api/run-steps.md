---
title: "Run 步骤语法"
description: "客户端编写工作所用的步骤语法、每个动作接受的参数、模型轮次如何扩展出更多工作，以及内核将步骤编译成的任务类型。"
---

# Run 步骤语法

客户端在编写工作时提交的声明结构，以及内核如何将其编译成可执行任务图。步骤按编写顺序依次放置；内核之外的任何调用方都不直接编写依赖边或同步屏障（[运行（Runs）](runs.md)）。步骤可声明的工具见[Run 工具目录与别名](run-tools.md)，模型在运行期自行扩展任务图所调用的工具见[Run 编排工具](run-orchestration.md)。

## 步骤信封 {#the-envelope}

步骤信封格式为 `{steps: [...]}`，每个步骤是仅含**一个**动作键（verb key）的对象：

```text
{ "tool":  { "name", "input"?, "route"?, "executor_context"?, "key"?, "timeout_ms"?, "model_defaults"?, "detached"?, "lifetime"?, "wake"?, "on_failure"?, "visibility"?, "after"? } }
{ "model": { "prompt", "key"?, "model", "workload"?, "tools"?, "instructions"?, "configuration"?, "compaction"?, "executor_contexts"?,
             "fan_on_failure"?, "detached"?, "lifetime"?, "wake"?, "on_failure"?, "visibility"?, "attachments"?, "after"?, "results"?,
             "kernel_tools"?, "runner_executor_public_ids"?, "runner_tool_names"?, "mcp_tools"?, "model_selection"?, "fallback_models"? } }
{ "ask":   { "prompt", "options"?, "multi"?, "fields"?, "indefinite"?, "key"?, "timeout_ms"?, "detached"?, "lifetime"?, "wake"?, "on_failure"?, "visibility"?, "after"? } }
{ "wait":  { "task", "run_public_id"?, "key"?, "timeout_ms"?, "detached"?, "lifetime"?, "wake"?, "on_failure"?, "visibility"?, "after"? } }
{ "parallel": [ step | [step, ...], ... ], "until"?: "all" | "any" | k, "losers"?: "cancel" | "run_out",
  "key"?, "on_failure"?, "lifetime"?, "wake"? }
```

## 编写顺序即等待依赖图 {#written-order-is-the-graph-of-waits}

每个步骤默认等待排在它前面的步骤（即此前已放置的所有前沿末端）；`parallel` 会并发运行其所有成员，排在 `parallel` 后面的步骤会等待全体成员完成；若 `parallel` 的某个成员本身是数组，则该数组内的步骤在扇出分支内部按顺序串行执行。

数据读取绝不由书写位置隐式决定：`model` 步骤仅按顺序读取其自身的 `prompt` 以及 `results` 显式点名的任务结果，除此之外概不读取——既不隐式读取前一个步骤的输出，也不隐式读取并行扇出的各成员，更不读取其他步骤的会话上下文。唯一的例外是该 Run 自身的主线会话：编写信封中的**顶层** `model` 步骤会自动延续主线（首个顶层模型步骤延续当前 Run 尾部，后续顶层模型步骤依次延续前一个顶层模型步骤），因此其请求会在 `results` 点名的结果之前先行重放该主线轮次的历史。而位于 `parallel` 成员内部的 `model` 步骤则始终是从自身 `prompt` 全新起步的独立智能体分支（无论该扇出是否启用竞速），绝不会成为主线。因此，最经典的多分支汇总编排只需写成一个扁平列表——一个由多个模型分支组成的 `parallel` 扇出，紧跟一个在 `results` 中点名这些分支的顶层综合步骤——每个步骤都只维护一条清晰的对话链与一份稳定的缓存前缀。`tool`、`ask` 与 `wait` 步骤不读取任何前文。

步骤上的 `detached: true`（对应节点表列同名字段）表示**当前信封不等待它完成**：后续步骤在放置时视同该步骤不存在；标记为 `detached` 的 `model` 步骤仍会等待其前置前沿就绪后才启动，但仅从其自身的 `prompt` 起步而不携带主线历史（其声明的 `results` 依然生效），其最终输出由内核按唤醒机制投递回 Run（唤醒轮次）——这与模型调用非阻塞 `delegate_task`（未设 `wait: true`）时为其整个子图所使用的底层机制完全一致。

`parallel` 扇出的 `until` 指定需要多少个成功分支即可结束：`until: "all"`（默认）不放置屏障行；`"any"` 与法定人数整数 `k` 则由内核放置**一个**隐藏的 `join_task`（键名为显式指定的 `key` 或自动生成的 `s{n}-parallel-{i}`），并由 `losers` 指定竞速决出胜负后如何处置败北分支——`cancel`（所有公开接口的默认值）或 `run_out`；在 `all` 扇出上传入 `losers` / `key` / `on_failure` 会分别拒绝并返回 `invalid_losers` / `key_needs_a_race` / `invalid_on_failure`。每个请求信封最终必须收敛于单一挂载末端：拥有多个出口的 `all` 扇出后面必须紧跟一个后续步骤（否则报 `fan_needs_follower`），而竞速扇出因其自带单一屏障节点可以直接作为信封末尾。信封本身不能为空（`steps_required`），`parallel` 成员列表同样不能为空（`empty_parallel`）。

## after 与 results {#after-and-results}

叶节点步骤接受 `after?: [key, ...]`：声明仅等待完成、不读取输出的额外前置依赖。模型步骤还接受 `results?: [key, ...]`：在等待这些生产者完成的同时，按声明顺序读取它们的最终结果信封——这便是该模型步骤除自身 `prompt`（以及顶层 `model` 步骤所延续的主线历史）之外读取的全部输入。

同一主线轮次绝不会被重复读取两次：当顶层模型步骤在 `results` 中点名了其请求本身就会作为主线历史重放的那一轮时，该轮回答只会通过历史重放进入请求一次，不会再额外包装一份结果信封，而 `results` 中的其他条目仍保留各自的结果信封；至于被延续轮次自身历史中更早重放过的模型步骤，不属于当前直接延续的轮次，仍会照常生成结果信封。

`after` 与 `results` 均可引用当前信封中位置靠前的叶节点与已放置的竞速组，在客户端编写的信封上还可按 key 引用当前 Run 中更早创建的任意任务行——客户端正是通过这种方式跨多次追加（append）传递结果；若被引用的任务仍在排队或运行中，当前步骤会像等待普通前置节点一样等待它结算。重复引用、自引用或前向引用、未知 key、跨 Run 引用以及引用 `all` 扇出（因其不生成屏障行，无 key 可指代）均会被拒绝；竞速组自身的内部成员也不能引用所属的竞速组（因为竞速屏障放置在成员之后）。

按 `key` 引用一个竞速组等价于在**其屏障节点**上建立一条依赖边（而非依赖各成员），且在 `results` 中读取的是该竞速组决出的胜出结果——与以该竞速组收尾的后台分离子图所投递的结果以及 `wait` 工具返回的结果完全一致。成功结算的屏障节点本身从不充当历史素材：`input_from` 绝不会指向屏障节点。反之，若直接点名引用竞速组内部的某个具体成员，则会直接等待该成员并读取该成员自己的结果信封：此时当前步骤构成该成员的活跃消费者，竞速决出胜负时会将其作为共享工作予以保留而不会取消它——因此，若想读取竞速结果，请务必引用竞速组自身的 `key`。

对任务 key 的引用会自动追踪生产者的完整逻辑闭环，穿透模型工具扩展轮次、拥有子操作的父工具，或任务图中编写的正在等待回答的 `ask` / `spawn(wait: true)`；非等待模式的 `spawn` 则仍返回其即时启动确认回执。显式引用只会叠加在书写顺序依赖之上，绝不会替换书写顺序依赖，也不会将生产者的生命周期所有权转移给消费者。

### 引用实际读取的内容 {#what-a-reference-reads}

被点名引用的模型回答仅作为结果素材注入，绝不会替换读取方的会话历史：读取方拿到的是生产者在跑完所有工具轮次之后的最终回答文本，而非生产者的完整请求上下文。竞速组只能通过按名引用被读取：`results: [race]` 读取竞速结算瞬间捕获的胜出选择（若竞速失败，则为已捕获的部分胜出结果加上失败信息），绝不会读到未被选中的成员；排在竞速组之后但未在 `results` 中点名它的步骤只会读取自身的 `prompt`（顶层 `model` 步骤还会读取所延续的主线）。跨多次追加时规则完全相同：后追加的信封只能按 key 显式读取早先信封中的任务行，绝不按位置隐式读取。

## lifetime {#lifetime}

每个步骤均接受 `lifetime?: "turn" | "conversation"`。省略时继承外层编写上下文；普通根节点默认为 `conversation`。显式指定值会覆盖该步骤自身工作及其派生的所有后代节点，但不影响同级的后续兄弟步骤。`parallel` 组上指定的值作为其内部各成员的默认值。依赖关系不会传递 `lifetime`。

`turn` 生命周期即使在后台分离（`detached`）工作上也会施加最终交付义务：在该 Run 的回复正式定稿前，其结果必须被消费综合。未被同步消费的 `conversation` 生命周期后台结果则会在原回复定稿之后，通过独立的补充轮次（supplementary turn）送达，哪怕该后台任务提前跑完也是如此；但这不会免除任何前台依赖或失败挂起。独立 Run 始终等待其名下全部工作结束。在最终回复已交付之后，追加或重试任何试图新增 `turn` 生命周期工作的请求都会以 `turn_already_delivered` 拒绝；重放此前已成功的追加回执则保持不变。完整示例与取消边界见[DAG 与代码编排](../../build/orchestration.md)。

## wake {#wake}

每个步骤同样接受 `wake?: "auto" | "passive"`，沿用相同的外层上下文与后代继承规则；普通根节点默认为 `auto`。它控制主回复定稿之后后台完成邮件的唤醒行为：`auto` 会启动一轮新的模型回复；`passive` 则仅向会话历史写入一条内核来源（kernel-origin）的 `message` 而不调用模型，待下一次活跃输入到来时由模型一并读取。静默邮件走常规输入队列，不会阻塞后续活跃输入，且无需存在可用模型即可物化落库。`wake` 不会改变显式 `results` 读取、显式前置依赖，也不会免除 `turn` 生命周期工作必需的轮内最终综合。`wake`、`lifetime` 与同步等待三者彼此正交独立；依赖关系不会传递 `wake` 策略。

## 键、可见性与失败策略 {#keys-visibility-and-failure-policy}

每个步骤均支持：

- `key`：匹配 `[A-Za-z0-9][A-Za-z0-9_-]{0,63}`，在同一 Run 内唯一；省略时自动生成 `s{revision}-{verb}-{n}`。
- `visibility`：按任务类型设有默认值（模型任务为 `visible`，工具任务为 `collapsed`，`ask` / `wait` / 屏障任务为 `hidden`）。
- `on_failure?: absorb | propagate | halt`：各类型默认值分别为——模型任务默认 `halt`（执行失败时进入关注挂起等待修复，由 `retry` / `abandon` 裁决）；`wait` 默认 `absorb`；工具 / `ask` / 屏障默认 `propagate`（客户端编写的流水线步骤若无法运行则跳过下游依赖）。

模型故障恢复统一使用有界供应商重试与已捕获的有序回退模型列表，步骤上不能叠加另一套重试预算；传入 `retry` 步骤选项会以 `unknown_step_option` 拒绝。内核驱动的模型工具扇出在结算语义上有所不同：实际运行但返回业务错误的工具属于**已完成（`completed`）**任务，其结果中携带供模型阅读的错误信封；至于根本未能运行的工具故障，内核统一按 `absorb` 编写该扇出任务，确保后续延续轮次始终能获知发生了什么。

模型任务触发 `conversation_cost_limit_reached` 拒绝时，无论编写时声明何种策略，实际生效策略一律强制为 `halt`：其下游依赖保持等待显式修复，而任务返回的 `on_failure` 字段本身保持不变。详见[失败策略](run-statuses.md#failure-policies)。

## 任务的读取结构 {#what-a-task-reads-back-as}

在 Run 执行轨迹（trace）与单任务详情读取中，任务包含以下字段：

| 字段 | 含义 |
| --- | --- |
| `key` | 任务自身的唯一键 |
| `kind` | `model_task`、`tool_task`、`await_task`、内核屏障 `join_task`，或持有轮内子会话报告义务的 `delegation_task` |
| `lifetime` | 解析后生效的生命周期：`turn` 或 `conversation` |
| `wake` | `auto` 或 `passive` |
| `status` | 任务状态（调度引擎内部的 `queued` 对外统一呈现为 `waiting`） |
| `on_failure` | 步骤编写时声明的失败策略 |
| `model?`, `tool_name?`, `tool_alias?` | 实际运行的模型或工具，以及调用时使用的别名拼写 |
| `result?`, `error?` | 任务的结算结果摘要或错误信息 |
| `visibility` | 任务行自身的可见性标记 |
| `result_delivered_at?` | 仅当后台结果晚于所属轮次存活、并已由内核作为内部输入投递回会话时出现 |

**`after?`** 为任务在任意状态下的当前依赖键列表，根节点无此字段。当模型任务扩展出更多后续工作时，内核会动态更新依赖列表；任务结算本身不会清空 `after`。

**`waiting_on?`** 为任务当前仍在等待的上游未结算任务键列表，仅当任务尚未消耗任何执行动作时（处于 `waiting`，或工具调用处于 `needs_approval`）才会出现，且仅列出尚未结算的上游任务。一旦任务启动，其 `status` 本身就指明了正在等待的对象（内核、执行机器或人类）；一旦结算，等待问题已无意义（例如竞速屏障在其他分支尚在运行时即可提前完成，若仍保留实时等待列表反而会与完成状态自相矛盾，而静态的 `after` 则不会）。

**`failure_resolution?`** 是人工裁决维度的印记：放弃时为 `abandoned`，人工取消分支时为 `canceled`。策略为 `absorb` 的失败默认自动消解，不留印记。客户端判定未解决失败时还应结合 `kind` 与 `error.key` 检查：模型任务的会话成本上限拒绝在实际生效的 `halt` 规则下始终视为未解决，直至人工裁决。

**`target?`** 对于 Runner 调用为 `{executor_public_id, display_name?}`，表示在准入时冻结的不可变目标 Runner，派发前即已存在且在执行器撤回服务后仍予保留。对于 MCP 调用则为 `{kind: "mcp", connection_public_id, display_name?, account_label?, tool_name}`，其中 `tool_name` 为远端工具名，UUID 锁定具体的外部连接账户（即使显示名称事后修改也不受影响）。MCP 调用由内核直接发起 HTTP 请求，不存在执行器收件箱投递或认领过程。单任务详情读取还包含 **`effect_profile?`**，即准入时冻结的工具副作用画像；MCP 工具固定采用 `kind: "write"`、`destructive: true`、`effect_scope: "open"`、`idempotency: "none"` 与 `reconciliation: "none"`。请求人工审批时，客户端应将目标地址、可调用名称 `tool_alias || tool_name`、输入参数与副作用画像一并展示。

`target` 与 **`addressed_to?`** 含义不同：后者表示已启动的工具调用或提问投递给了谁——定向投递行为 `{role, executor_public_id}`，工具提供方池（pool）行为仅含角色的 `{role: tool_provider}`，而在内核自执行工具或模型任务上无此字段（[执行器宣告](executor.md#where-a-tool-call-goes)）。**`claimed_by?`** 为 `{executor_public_id}`，记录实际认领该调用的执行器快照（即便该执行器日后被移除仍保留），认领前无此字段。

**`approval?`** 为 `{origin, decided_by?, decided_at}`，记录工具调用跨越审批阶段的决定事实，做出决定前无此字段。`origin` 取值为 `mode`（`bypass` 直通）、`rule`（命中允许规则）、`author` 或 `kernel`（由任务行的编写者预先批准），或 `human` / `agent`（由具体主体批准或拒绝——结合任务 `status` 与 `error.key` 区分获批或被拒）；最后两种情形下 `decided_by` 记录做出决定的主体公开 UUID。

屏障节点的 `until` 与 `losers` 会在任务图路由（`/graph`）中返回以供绘图展示。除此之外不暴露内部实现细节：既不在轨迹行上暴露某轮是主线延续还是编排分支，也不单独标记某步骤最初是否以 `detached` 放置。

## 四个步骤动作 {#the-four-verbs}

- `model` —— 包含 `model: {model: "provider/ref", reasoning_enabled?, reasoning_effort?}`（在此 API 入口为必填；任务级子操作则可继承其冻结的模型默认值），独立的推理开关与推理强度遵循[模型与供应商发现](models.md#reasoning-selection)规则；以及 `workload?: text_generation | image_generation`（默认 `text_generation`）。
  图像生成步骤是一条有限提示词分支：绝不读取文本会话历史，也不接受 `tools`、`instructions`、`compaction`、推理控制项或 `results`。其 `configuration` 使用所选图像模型的生成参数，参考图片通过下文同一套经鉴权的 `attachments` 字段传入。任务级模型子操作可继承图像类的 `model_defaults`；但从文本上下文发起的图像子操作必须显式指定图像模型，不会继承文本模型、生成选项、工具、系统指令、压缩策略或回退策略。图像步骤的输出携带持久化上传资源链接（`resource_link`），且 `ModelTask` 投影包含 `workload` 字段以便读取方区分结果形态。
  `prompt` 在此入口及任务级模型子操作中均为必填（唯有内核自动生成的延续轮次不带 `prompt`）。`attachments?: [upload_public_id, …]` 携带随附于提示词旁的文件——必须是调用方自己暂存的上传文件（创建 Run 时按创建者校验，追加步骤时按当前操作成员校验），绑定存活生命周期并与提示词文本组装为同一条消息；格式错误或空数组按位置返回 `invalid_attachments`；内核自动轮次或模型发起的任务子操作均不可编写该字段。模型轮次读取附件的方式与会话输入入口一致：当目标模型通道原生支持图片/文件输入时以原生多模态块传入，否则在原位生成 `[Attachment: …]` 索引行。普通文件在该索引行中携带 `nexus://uploads/<public_id>` 引用，供该 Run 当前活跃认领者通过执行器附件接口读取；后续轮次通过重放已封存前缀继续读取该索引。
  支持 `configuration?` 与 `tools?: [tool objects]`（声明的工具面原样存储，并作为一等请求字段发往模型供应商，结合[档案的函数严格模式默认设置](profile.md)保留可选参数——受模型的 `tool_calls` 能力门控；空数组或非对象元素返回 `invalid_tools`；若某个未声明工具的步骤延续了同一供应商、同一模型上曾发送过工具的前置轮次，系统仍会按值携带上一轮的 `tools` 并配合 `tool_choice: none` 发送——因为工具列表位于缓存前缀最前端且绑定了待重放的推理块，保留工具列表同时禁止调用既能守住缓存前缀与推理合法性，又使当前步骤自身的声明工具集维持为空）。已完成轮次产生的工具调用会归一化为封存的 `tool_calls` 信封附在回答旁侧（含 id / name / arguments / ordinal，严格保持调用顺序，供工具扇出展开与后续延续轮次共同读取）。支持 `instructions?`（系统通道：位于供应商原生系统字段上的字节稳定块，占据最利于缓存命中的位置，而非普通对话消息）以及 `fan_on_failure?: absorb | propagate`（控制本轮驱动器展开的工具扇出失败策略，默认 `absorb` 以确保未能运行的工具仍作为错误信封反馈给模型；`propagate` 为快速失败选项；无论选择哪一种都会由后续所有延续轮次自动继承，使整条主线贯彻同一编写意图）。模型步骤还接受 `model_selection` 与 `fallback_models` 以捕获模型选择意图与有序备选列表；省略时继承所属 Run 的设置，空数组则禁用自动切换，详见[模型选择与恢复](models.md#model-selection-and-recovery)。

- `tool` —— `name` 为目标实际提供的工具执行名。传入内核工具名会以 `reserved_tool_name` 拒绝，但显式路由至 Runner 的源技能（source skill）或显式路由至 MCP 连接的远端工具除外。
  `route?: {kind: "runner", runner_executor_public_id?: UUID}` 选择向 Runner 投递。省略 UUID 时在准入瞬间解析一次宿主的可空默认 Runner；若宿主无默认 Runner 则拒绝并返回 `runner_target_required`，显式传入 `null` 返回 `invalid_tool_route`，目标 Runner 未提供所选工具则返回 `tool_not_served`。未传 `route` 时系统绝不会凭工具名猜测推断 Runner。已获准入的调用可一直等待离线目标上线直至任务自身截止时间到期。任务级子操作发起的子工具调用会针对冻结上下文解析已声明的可调用名，任何试图越权扩大工具范围的调用都会以 `unknown_tool_name` 或 `tool_route_mismatch` 拒绝。
  `route: {kind: "mcp", connection_public_id: UUID}` 选择人类监护人名下的一条 [MCP 连接](mcp-connections.md)。UUID 为必填（省略报 `mcp_target_required`，显式传 `null` 报 `invalid_tool_route`）。`name` 为远端工具名（即便恰好与某个内核工具重名也合法）。该路由绝不会回退到内核工具或其他执行器。连接对回答方 Agent 不可用或工具不在连接当前目录中时拒绝并返回 `mcp_connection_unavailable`。准入阶段会冻结连接 UUID，实际发起外部网络 IO 前仍会复核当前权限；MCP 调用复用相同的审批、截止时间与结算规则，但不经过执行器认领。
  `input` 为 JSON 对象（省略时默认 `{}`）；`timeout_ms?` 设置超时时钟。合资格的执行器还可在独立工具步骤上消费显式传入的 `model_defaults`：`model`、`workload`、`configuration`、`tools`、`instructions`、`compaction`、`on_failure`、`fan_on_failure`、`kernel_tools`、`runner_executor_public_ids`、`runner_tool_names`、`mcp_tools`、`model_selection` 与 `fallback_models`。导入意图的语法与准入期组装器同模型步骤完全一致。这只是为其冻结的子任务编写上下文，不代表内置语言运行时，也不承诺执行器当前在线。由模型轮次展开的工具则直接继承声明它的模型轮次上下文，详见[任务级子操作（Executor operations）](executor-operations.md)。

- `ask` —— `prompt`（人类在单任务详情上读到的问题文本）、`options?`（作为数据传入的候选项数组，每项为一个字符串，按展示顺序排列；格式不符报 `invalid_ask_options`）、`multi?`（允许选择多项时设为 `true`；非布尔值报 `invalid_ask_multi`）、`timeout_ms?`（单次挂起上限截断为 24 小时）；客户端编写的 `ask` 会在创建时签发一枚 `resolution_token` 并随创建/追加回执返回。候选项落库在该等待行上，随问题的每一次读取一并返回——包括单任务详情中与 `prompt` 并列的 `options` / `multi`，以及执行器收件箱中的 `ask` 通知行——提问者未提供时则省略。最终回答为人类提交的文本（与常规一致封装在 `<answer>` 中，任何参考实现都不会把选项列表回显进答案）。
  由成员直接编写的 `ask` 还可设置 `indefinite: true`，用于提交方应用自行管理的外部协同挂起：此时必须省略 `timeout_ms`；同时传入两者、`indefinite` 非布尔值，或从模型/执行器发起的工作中请求无限期等待均会以 `invalid_indefinite` 拒绝。省略、传 `null` 或 `false` 则保持常规有限默认时长。无限期挂起不设截止时间，持续保持 `dispatched` 且不触发人类关注广播，直至被显式解决或取消；它本身不授予后续工具免批执行的权限。

- `wait` —— `task` 按任务 key 指定既有工作；可选的 `run_public_id` 指定源执行的公开 UUID（默认当前 Run）。会话托管的 Run 还可观测同一会话中更早的 Run；独立 Run 只能观测自身。`timeout_ms` 遵循等待时钟规则：默认 1 小时，请求上限 7 天，单次挂起截断上限 24 小时。该动作创建一个由内核派发并持有的普通 `await_task`，回执中不签发 `resolution_token`，也不进入任何执行器收件箱，默认 `on_failure` 为 `absorb`。单任务详情会额外返回 `wait: {run_public_id, task, timeout_ms}`，展示解析后的源 Run UUID 与编写的超时毫秒数（省略时为 `3600000`）。目标未知或无权访问拒绝并返回 `wait_target_not_found`；直接等待自身或祖先节点拒绝并返回 `wait_cycle`。等待过期或取消仅结束本次观测本身，不影响被观测的目标任务。有关“逻辑完成”的定义及重复观测与回执邮件的交互，请参阅 `wait` 工具说明。

## 轮次驱动器 {#the-round-driver}

以工具调用作答的模型轮次只是本轮对话的中间一环，而非终点。内核会在写入模型回答的同一个数据库事务内，通过与客户端完全相同的入口和步骤语法自动展开后续节点：先放置一个 `parallel`（每个工具调用对应一个 `tool_task`，携带供应商返回的 `tool_call_id` 作为配对键、解析后的参数作为 `tool_input` 以及扇出失败策略），紧接着在后面放置一个延续 `model_task`——按位置关系，该延续轮次自动等待整个工具扇出完成，并读取原轮次及所有工具结果。延续轮次完整继承源轮次的全部请求配置面（模型、推理强度、生成选项、工具集、系统指令）；若源轮次原本是该 Run 的最终交付目标（deliverable），交付目标指针会自动前移至该延续轮次——确保 Run 绝不会在仅发出了工具调用的中间轮次上提前宣告完成。原本挂载在源轮次之后的所有排队消费者（后续步骤或分支延续轮次）也会通过挂载转发（attachment forwarding）统一移交给新的延续轮次，确保没有任何下游节点会把中间的工具调用过程误读为最终回答。

### 不设轮次上限，仅设重复刹车 {#no-ceiling-one-repeat-brake}

Run 的规模随模型行为自然伸展——每次调用一行工具任务、每轮扩展一个延续节点——内核不对轮次数、任务总数或模型步骤数设硬性天花板：长程任务本就是常态，并发度才是唯一的容量控制手段，且由准入平面统一负责。下文列出的单次请求信封上限仅作请求卫生校验，绝非累计总额限制。

内核真正加以限制的是**毫无新意的死循环重复调用**。系统会将每一轮发出的调用与其结算结果配对检视：调用侧取落库记录（内核工具名与映射后的输入；超出参数大小上限的调用则不含参数），结果侧取最终结算内容——已完成结果取其文本、图片及是否为错误；其他终态取其错误键与详情；由分支或子会话直接回答的 `delegate_task`、`spawn` 或 `wait` 取最终回答而非启动回执；后台模式的 `delegate_task`、`spawn` 或 `send` 仅取启动回执（其启动的后台工作留待实际投递结果的那一轮再行判定）。

如果某一轮的所有调用元素在此前同一链条上的最近 16 轮内都已出现过，且本轮模型没有收到任何新信息，该轮即判定为**陈旧轮次（stale）**：新落地的介入输入（steer）、`ask` 的回答、新编写的任务简报或显式重跑（人工重试、模型调用重试或恢复）都会使轮次被视为新轮次；压缩标记以及未发起任何工具调用的轮次则会截断回溯窗口。当截至模型刚刚读完的那一轮为止已连续出现 8 个陈旧轮次，且模型再次只请求那 16 轮里已经调用过的相同组合时，内核会以 `round_expansion_refused`（详情为 `repeat_call_loop`）直接拒绝展开该轮，使该轮失败并交由 `halt` 策略处置——在主线上会挂起等待人工介入；在分支内部则作为失败轮次写入结果信封交给下游消费者。因此，结果一成不变的循环调用会在最后一次出现新结果后的第 8 轮被刹停；结果每次都在变化的调用（例如逐条消费队列）绝不会被误拦；单个结果恒定不变的重复调用会在第 10 轮被拒绝。工具扇出按集合比对：对已出现过的调用重新排序或重新分组不算新调用。整轮仅包含 `read_process` 轮询调用属于 Runner 设计内的正常等待：绝不拒绝、绝不判为陈旧且不计入连续计数——除非同轮伴随了上述新输入或额外投递素材（此时正常计入窗口）。无论 Run 多长，重复刹车最多只向前回溯 24 个轮次。

### 内核物化的任务行 {#kernel-materialized-rows}

上述由驱动器自动展开的行属于内核物化行：`revision` 不会递增（该版本号仅用于协调外部并发写入者，不追踪内部执行演化），不执行乐观锁 CAS 校验，且公开追加入口禁止客户端传入 `tool_call_id`（返回 `invalid_tool_call_id`）——客户端不得伸手伪造其他轮次的工具配对结果；主线标记同样由内核末端继承维护，不可在步骤中手写。模型轮次当且仅当返回了工具调用时才会继续展开，绝不盲信任何供应商返回的 `stop_reason` 字面值。

参数不是合法 JSON 对象的工具调用仍会照常生成一行任务（配对铁律要求有调用就必有配对结果），并立即以 `invalid_tool_arguments` 标记失败；被供应商因达到输出上限（`max_tokens`）而在半途截断的流式调用，会原封不动带着已流出的半截残缺文本进入此处（绝不会被静默替换成空对象 `{}`），从而安全拦下不执行，并将拒绝原因作为工具结果反馈给下一轮延续节点。特别地，当该模型轮次自身的 `finish_quality` 为 `output_budget_exhausted` 时，这类无法解析的半截调用会以 `truncated_tool_arguments` 失败，其 `error_detail` 明确指出截断原因（`"the response hit the output token limit and its arguments are incomplete. Re-issue it with complete arguments."`），延续轮次读到的结果信封在错误键后紧跟这句说明——让模型清楚知道**为什么**失败，而不是只看到一句笼统的“JSON 格式错误”。同一批次中已经完整输出的兄弟工具调用仍会照常执行，绝不会因单个调用截断而拒绝整批。

参数体积超过单个工具任务上限（规范化 JSON 64 KiB，即 `tool_input` 上限）的调用，会以空参数落库并立即以 `tool_input_too_large` 失败，其 `error_detail` 写明实际发送字节数与上限（`"Its arguments are N bytes, over the 65,536 bytes one tool call may carry. Re-issue the work as several smaller calls."`），同批其他兄弟调用照常执行。参数包含行存储无法容纳的值（如携带 U+0000 / JSON `\u0000` 的字符串，或规范化编码器拒绝的数值）时，同样以空参数落库并以 `invalid_tool_input` 失败，`error_detail` 带上编码器的具体说明句（`"A string carrying U+0000 cannot be stored: remove it before submitting."`），不会令模型轮次本身失败，兄弟调用也照常运行。模型原始输出的完整参数文本仍保留在该轮待重放的助手消息中，因此发出超大调用的轮次可能会在下一轮请求前触发上下文压缩；届时若由摘要替换该轮，摘要指针会保留该调用的失败错误信封，若走剪枝分支（`prune`）同样会原样保留该错误信封（参见上下文压缩规则）。工具名超过行存储上限（128 个字符）的调用按常规未声明工具处理，单独以 `unknown_tool` 失败；供应商返回的调用 ID 若超过 128 个字符，则由内核生成新的配对键替换，重放的工具调用与其结果统一携带这枚替换后的配对键。

### 主线（Mainline） {#the-mainline}

延续轮次承载着引擎的主线程标记：由带有该标记的模型任务串成的链条**就是**主线——这是严格的结构属性，绝不靠任务键的字符串命名规律去猜测。执行轨迹（trace）不渲染该标记；客户端通过**演进记录（transcript）**追踪主对话流，其中每一轮均携带布尔值 `mainline`（主线为 `true`，编排分支为 `false`）；需要将新步骤拼接到主线最新轮次之后的客户端则直接读取 `deliverable_task_key`：每当主线轮次展开延续轮次或触发唤醒轮次时，内核都会同步前移交付目标指针，因此只要编写者最初将主线轮次设为最终回答，该键就始终指向主线程的最前沿末端。

## 任务类型 {#task-kinds}

步骤最终编译生成的底层任务类型，以及各自挂起等待的机制。

### 工具任务（Tool task） {#a-tool-task}

承载 `tool` 步骤的 `name`、`input` 与 `timeout_ms?`（≤ 7 天；省略时挂起截止时间优先采用目标执行器针对该工具宣告的 `timeout_ms`，若未宣告则采用内核默认的 10 分钟——见[执行器收件箱](executor-inbox.md)中关于挂起截止时间的说明）；需要串行执行的多个工具步骤按先后顺序依次编写即可。工具任务挂起在其目标 Runner 上的机制与等待任务（await）挂起在持有者上的机制完全同构——同样基于编写超时派生截止时间、共用同一个超时清扫器与同一套结算引擎——且其结果只能通过执行器平面的提交入口（[执行器收件箱](executor-inbox.md)）回填，绝不接受成员平面写入。

### 等待任务（Await task） {#an-await-task}

由四类场景共用：人类提问、对既有工作的有限时长观测等待、`spawn(wait: true)` 对子会话首轮回复的等待，以及应用显式声明的无限期外部协同等待。人类提问携带 `prompt?`（问题正文：说不清自己在等什么的等待节点只会把一串冷冰冰的任务 key 甩给用户）与 `timeout_ms?`（≤ 7 天，默认 1 小时）。单次挂起实际生效的截止时间为 `min(timeout_ms, 24 hours)`——这是每个挂起节点独立计算的截断上限，绝非整个 Run 所有挂起共享的总配额：只要业务需要，同一个 Run 可以挂起任意多次（不存在累计挂起时长上限）。编写时指定的 `timeout_ms` 绝不会被改写，推进的只是派生出来的 `deadline_at`。显式声明 `indefinite: true` 的成员编写 `ask` 不设截止时间，仍由其 `resolution_token` 与所属 Run 管控结算与取消。有限时长提问、任务结果观测、子会话回复等待、工具审批窗口与工具执行截止时间则各自保持原有上限。注意关注挂起（attention hold）不属于任务挂起（park），完全不设倒计时。

**谁有权回答，取决于最初是谁发起的提问：**

- **客户端编写的 `ask`**（通过本 API 提交，也是唯一返回命令回执的入口）在创建时会签发一枚 `resolution_token`，且**仅**在该回执中返回（执行轨迹绝不暴露该令牌；重放创建 Run 的 `Idempotency-Key` 可找回种子步骤的令牌，重放追加步骤的 `Idempotency-Key` 可找回后续追加步骤的令牌）。回答此类任务时，除具备解决入口自身的成员权限外，还必须出示该令牌作为第二因子。
- **显式 `wait` 步骤或 `spawn` 的即时等待**由内核自身持有：其内部令牌绝不离开内核，不进入任何执行器收件箱，外部调用方也无法手动解决它；唯有被观测工作完成或常规挂起超时才能将其结算。`wait` 任务详情中会标明其观测的目标来源。
- **内核代为种下的等待任务**——即模型通过任务子操作发起的提问，或调用单次 `ask` 工具（`nexus.human.ask`）种下的提问——**不签发任何令牌**，因为内核内部指令不携带 `Idempotency-Key`、不持久化命令回执，也没有外部调用方可供交付令牌。此类提问完全凭解决入口自身的权限校验放行：即拥有该工作区的写入权限（与能够亲手编写该等待步骤的权限级别一致）。其执行轨迹投影不含 `resolution_token`，调用 `POST .../resolution` 时也无需传入该字段。

### 屏障任务（Barrier） {#the-barrier}

屏障节点绝不由外部手工编写：当 `parallel` 的 `until` 为 `"any"` 或数字 `k` 时，内核自动放置一个隐藏的 `join_task`；当 `until` 为 `"all"` 时不放置屏障行（后续步骤直接等待所有成员）。其 `losers` 决定屏障结算瞬间如何处置未胜出的其余分支：`cancel`（所有公开接口的默认值）会在屏障结算的同一时刻立即停止它们——上游分支中所有不再被任何活跃消费者等待的未启动任务一律取消（`error.key: join_loser_canceled`），按图结构保证绝不会误伤其他活跃分支或胜出分支仍需依赖的共享工作；`run_out` 则允许败北分支继续跑完（如实计费，其产出结果仍可供后续按 key 读取）。

一旦某个败北分支不再有任何活跃消费者需要它，其后续即使发生 `halt` 失败也不会将整个 Run 挂起为 `halt_failure`（该任务行自身仍如实记为 `failed` 且无 `failure_resolution`）；但若仍有其他活跃消费者依赖它，则继续遵循其声明的失败策略。竞速失败的屏障（`join_starved`、`quorum_unreachable`）以同样方式收尾：上游分支可能仍在运行，但只有其他独立消费者还会用到它们的结果。屏障上的 `result.outcomes` 是屏障结算瞬间的**静态快照**，因此快照里显示为 `waiting` 的上游节点此后可能已被取消；查看实时状态请读取对应任务自身的行。法定人数 `k` 大于扇出成员总数时会在编译期直接拒绝并返回 `unsatisfiable_until`；屏障完全按图结构确定性结算：`any` 在首个成员成功时立即完成，在所有成员均不可能成功时以 `join_starved` 失败；法定人数屏障在“已成功数 + 仍在途数 < k”时立即以 `quorum_unreachable` 失败。饥饿屏障绝不会无限期死等。

**竞速读取铁律：**竞速组只能通过按名引用被读取。在 `results` 中点名竞速组将读取屏障结算瞬间捕获的胜出集合——结算时尚在运行的成员即使赶在下游读取方启动前跑完，也绝不会混入该集合——若竞速失败，则读取已捕获的部分胜出结果加上屏障失败信息。没有任何步骤会按位置隐式读取竞速组成员，放置在竞速分支内部的任何节点（中间步骤、败北分支、或 `run_out` 分支的后续轮次）也绝不会自行冒出来回到调用方视野中：屏障节点统一代表了整个竞速组。因竞速失败但获准继续运行的延续轮次会保留其延续的对话历史，且仅在显式点名该竞速组时才会读取其失败结果。在 `results` 中直接点名某个具体成员则是完全独立的引用：它会一直等待该生产者的最终结果并将其纳入请求，哪怕该成员是在输掉竞速之后才跑完的。

## 结构化类型问题 {#typed-questions}

`ask` 可以传入结构化的 `fields` 定义来替代顶层的 `options` 与 `multi` 提示。同一份字段定义会同步暴露在单任务详情与收件箱 `ask` 行上，并在客户端断线重连期间始终随该等待任务持久化保留。

```json
{"ask":{"key":"settings","prompt":"Choose delivery settings","fields":[
  {"name":"enabled","label":"Enable delivery","type":"boolean","required":true},
  {"name":"count","label":"Copies","type":"integer","required":true},
  {"name":"format","label":"Format","type":"choice","options":["pdf","text"]}
]}}
```

每个字段包含 `name`、`label` 与 `type`；`required` 默认为 `false`。字段名在单次提问内唯一且匹配 `[a-zA-Z][a-zA-Z0-9_]{0,63}`；`label` 为非空文本。支持的 `type` 包括 `string`、`integer`、`number`、`boolean`、`choice` 与 `multichoice`。`choice` 与 `multichoice` 字段必须提供 `options`（1–64 个不重复的字符串），其他类型不接受 `options`。单次提问可定义 1–32 个字段，整份定义经规范化 JSON 编码后上限为 64 KiB。包含未知字段属性、混用顶层 `options` / `multi` 与 `fields`、结构畸形或超出体积上限均会在编译期产生 `invalid_ask_fields` 错误。

提交的回答是以字段 `name` 为键的 JSON 对象；可选字段可省略。`required: true` 要求对应键必须存在：空字符串 `""` 与空多选数组 `[]` 均属于合法值。传入 `null`、未知字段名、不在候选列表内的选项、包含重复项的多选值或企图依赖隐式类型转换均会被拒绝：`false` 与 `0` 是合法类型值，但字符串 `"false"` 与 `"0"` 不能替代它们。`integer` 字段要求传入整数 JSON 值；`number` 字段额外接受受支持的有限十进制数值。不支持默认值、嵌套表单、任意 JSON Schema、条件显隐字段、密钥输入控件或文件上传字段。

通过[解决任务](runs.md)接口传入 `answer` 提交回答。客户端编写的模型步骤通过在 `results` 中点名该 `ask` 的 key 来消费回答；模型自己调用的 `ask` 则通过自动延续轮次直接读取。回答问题仅用于采集结构化数据，绝不等同于批准后续的工具调用。尚未支持结构化类型问题的客户端必须明确提示该限制并让问题保持待答挂起，切勿擅自提交纯文本或空回答充数。

## 已捕获的执行器上下文 {#captured-executor-context}

由成员编写的模型步骤接受 `executor_contexts`：这是一个以具体执行器公开 UUID 为键、以不透明 JSON 对象为值的映射表。同一字段也可在独立工具步骤的 `model_defaults`、会话输入的创建/更新以及定时调度的创建/更新中传入，整体受配置快照 JSON 大小上限约束。UUID 键会自动归一化为小写；归一化后出现重复键或值非 JSON 对象均会被拒绝。

由成员编写的工具步骤还可直接携带针对其具体目标的单数形式 `executor_context`；若同时提供了单数字段与映射表中同一目标 UUID 的条目，两者的值必须完全一致。捕获到的值会作为 `executor_context` 随[可执行任务行](executor.md#executor-context)投递给目标执行器。Nexus 将该载荷视作纯应用层不透明数据：既不会解析其中的路径，也不会替应用查询键值存储（Store）去补全缺失字段。切勿在该载荷中存放凭据密钥。

模型自动扩展出的延续轮次会原样继承已接受的映射表，且无权替换它。每个派生生成的工具调用只会收到与自身实际执行地址相匹配的那一份上下文值（工具提供方同理）。工具提供方池（pool）的浏览者与认领者遵循[执行器上下文选择规则](executor.md#executor-context)；若目标地址未配置对应条目，系统绝不会回退借用其他地址的值。模型工具调用参数与发往供应商的工具 Schema 中均不包含任何上下文字段。任务重试、工具审批、上下文压缩、重新生成与子会话派生均通过既有的执行配置快照完整保留已捕获的上下文。后续独立提交的新输入可捕获新的映射表；修改当前默认设置不会改写已获准入的在途任务。
