# DAG 与代码编排

Nexus 将会话当轮的直接回复与该轮启动的全部工作解耦。一个轮次可以先完成回复，而其关联的 Run 仍在后台继续推进衍生任务；子会话则拥有独立的轮次历史，在返回首轮结果后仍可持续对话复用。设计编排时，请先选定承载工作的资源原语，再决定是否同步等待结果。

## 选择合适的编排资源 {#choose-the-resource}

| 场景需求 | 编排机制 | 归属关系与返回结果 |
| --- | --- | --- |
| 在空白上下文中执行一个或多个委托子任务，由调用方模型亲自读取子任务结果 | `delegate_task` | 当前 Run 内的模型分支。继承调用方的请求上下文表面，支持按需指定模型与收窄工具集，返回单条分支结果。 |
| 串行、并行或依赖前序结果的复杂操作流，且中间结果无需每步都回到主模型轮次 | Agent 的 `code` 工具，或任务级子操作 API（task operation API） | 单个父任务在内部派发子工作、观察结果并返回筛选后的最终输出。运行时归 Agent，底层任务调度归 Nexus。 |
| 需要后续持续多轮对话的智能体，或需要切换到另一套 Agent 配置执行 | `spawn` | 创建子会话。子会话的回答者拥有独立工具与策略，父会话后续可继续向其发送新输入。 |
| 向已有会话指派工作，且必须精确追踪该次指派本身的完成状态 | `request` | 向目标会话发送一条输入，并将一个完成跟踪任务（completion task）精确绑定到该初始轮次的执行上。 |
| 向另一会话投递普通消息 | `send` | 向目标会话投递输入（可选指定回答者），不建立任务依赖关系。 |
| 在两个固定的会话/Agent 端点之间建立双边消息通道 | `links` | 打开或关闭一条 `ConversationLink`，仅授予普通消息收发权限，不授予历史读取或取消权限。 |
| 等待并观察已启动工作的进展 | `wait` | 对某个 Run 内的指定任务键执行有界等待；仅观察，不改变归属也不重启工作。 |
| 无需会话消息记录的纯后台工作流 | 独立 Run（Standalone run） | 独立驱动的执行循环，没有后续会话轮次来接收回执邮件。 |
| 独立于当前回复之外的单次延时或周期性任务 | [定时调度（Schedule）](schedules.md) | 持久保存的指令；每次到期都在新建子会话中运行并将结果回传父会话。 |

`delegate_task({ prompt, model, wait })` 可为该子任务单独指定模型；省略时继承调用方谱系当前的有效模型。只要子任务的声明中仍包含 `delegate_task`，它就可以继续向下递归委托，Nexus 对委托深度不设硬性上限。

## 等待、生命周期与唤醒策略 {#waiting-lifetime-and-wake}

在 `delegate_task` 与 `spawn` 上，是否同步等待（`wait`）与生命周期归属（`lifetime`）是两个正交选项：

| 选项组合 | 当前轮次的即时行为 | 最终回复行为 |
| --- | --- | --- |
| `wait: false, lifetime: "turn"` | 模型与子工作并行继续执行 | 必须等子工作返回结果并经一轮模型汇总消费后，当前轮次才算最终完成 |
| `wait: true, lifetime: "turn"` | 在工具调用处阻塞等待 | 若 `spawn` 等待超时或被取消，当前轮次依然保留汇总该结果的义务 |
| `wait: false, lifetime: "conversation"` | 模型与子工作并行继续执行 | 当前回复可先行结束；稍后完成的子工作结果会作为内核回执邮件投递回来 |
| `wait: true, lifetime: "conversation"` | 在工具调用处阻塞等待 | 已建立的显式等待依赖依然生效 |

`wait` 默认为 `false`。省略 `lifetime` 时继承外层工作当前的生命周期设置；普通会话回复根任务默认为 `conversation`。`wake: "auto" | "passive"`（默认 `auto`）控制主回复结束后的回执邮件行为：设为 `passive` 时，结果仅写入可读历史，不会自动触发新一轮模型回复。

## 结果如何返回 {#how-results-come-back}

- 同步等待（`wait: true`）的调用直接将该结果作为配对的工具调用返回值读取。
- `turn` 生命周期的结果会在当前回复正式落定前进入一轮汇总模型轮次。
- 尚未在循环内消费的 `conversation` 生命周期结果，会等原始回复落定后转化为同一会话内的一条内核来源（kernel-origin）输入：若当前有轮次正在运行则排在其后，但优先于普通排队输入出队；在 `wake: "auto"` 且会话空闲时自动启动新一轮补充回复。
- 每份结果要么在当轮循环内被直接消费，要么作为回执邮件投递，绝不会重复投递两次。持久化状态与周期性恢复任务可兜底弥补丢失的唤醒信号。

由回执邮件触发的补充回复会沿用源执行所选定的模型、已捕获的有序回退列表以及模型选择约束条件，不会额外隐式回退到接收方当前的默认模型。如果所有允许的回退候选均已耗尽，Run 会停在 `needs_attention` 并标明失败任务与原因，已收到的子任务结果仍保留在提示词中。此时发起显式 `retry` 会在所选模型上创建一次全新的有界调用，同时保留已消耗的自动回退历史与原始执行截止时间；详见[模型选择与故障恢复](../reference/agent-api/models.md#model-selection-and-recovery)。

只有针对父会话所发输入的回复才会被中继回父会话；人类用户在子会话中单独发起的对话不会被复制回传。若多个独立子工作结果在消费前均已到达，且它们的原始请求方、模型、工具、审批策略与上下文策略一致，内核可将它们合并进同一次补充回复中，合并后该回复归接收会话所有。

## 正常完成与重新生成 {#normal-completion-and-regeneration}

模型返回不含工具调用的回答即结束当前模型轮次；但只有当指定交付的回答已完成、且所有剩余前台依赖与 `turn` 级义务均允许结案时，它才会成为该轮的最终回复。尚未决断的提问、待审批项与挂起（`halt`）失败仍需等待处理。正常的回复完成绝不会取消仍在后台运行的 `conversation` 级工作，后者的跨轮次结果稍后通过回执邮件送达。

对由 Run 驱动的回答执行重新生成（regeneration）会创建新的候选变体与新的 Run，并永久停止被替换候选变体下所有未完成的工作。重新切回查看旧候选变体绝不会复活已停止的工作。

## 客户端编排 DAG {#the-dag}

调用方只需编写有序步骤、并行组以及对前序叶子节点或竞速组（race）的引用，内核会自动构建底层依赖边。步骤在列表中的位置仅决定它等待哪些前置工作完成，绝不决定它读取哪些数据——模型步骤严格且仅按其 `results` 数组列出的顺序读取自身提示词与指定步骤的结果信封。

| 编排原语 | 语义说明 |
| --- | --- |
| 有序步骤序列 | 后续步骤等待当前前沿（frontier）全部完成 |
| 并行组，`until: "all"` | 所有分支依赖都必须满足；传播型（`propagate`）失败会跳过下游节点，挂起型（`halt`）失败等待人工裁决 |
| 并行组，`until: "any"` 或 `until: k` | 任意 1 个或任意 `k` 个分支成功完成即满足汇合条件 |
| `after: [...]` | 仅添加执行先后依赖，不读取前置结果内容 |
| 模型步骤上的 `results: [...]` | 添加执行依赖，并按所列顺序读取各目标最终的结果信封 |
| 在 `after` 或 `results` 中引用竞速组（race） | 等待该竞速组的汇合屏障并读取胜出分支结果；若直接点名某个成员，则改为单独等待该具体成员 |
| `losers: "cancel"` 或 `"run_out"` | 竞速组达成条件后，对其余未完成分支采取立即取消还是任其自然跑完 |

汇合成功仅代表执行流层面的完成事实，不代表业务答案正确：已完成的工具结果可能带有 `is_error: true`，已完成的模型回答也可能存在事实错误。单次请求配额上限：最多 64 个步骤、每个并行扇出组最多 32 个成员、每个模型步骤最多读取 33 份结果、请求载荷上限 1 MiB。

## Agent 代码编排 {#agent-code}

Agent 可以提供一个在 Nexus 外部用代码编排子操作的工具。rho 内置了 `code` 工具：一段拥有不可变 `params`、已声明 `tools` 与 `nexus` 辅助对象的异步 JavaScript 函数体。`await` 任意一次调用即可拿到已持久化记录的执行结果，从而在不额外消耗主模型轮次的情况下根据真实运行结果动态驱动后续逻辑。

```javascript
const patch = tools.bash({command: "git diff -- app lib test"});
const tests = tools.bash({command: "bin/rails test"});
const review = patch.then(result => nexus.model({
  prompt: "Review this patch for correctness:\n" + JSON.stringify(result),
}));
const assessment = Promise.all([patch, tests]).then(results => nexus.model({
  prompt: "Assess the patch and test outcomes:\n" + JSON.stringify(results),
}));
const findings = await Promise.all([review, assessment]);
const report = await nexus.model({prompt: "Combine these findings:\n" + JSON.stringify(findings)});
text(report.output || JSON.stringify(report));
```

`nexus.model` 继承父任务已冻结的默认模型与授权工具集；子操作可以进一步收窄工具集，但绝不能添加父任务未声明的工具。每次工具调用结果都完整保留其状态、错误标记与内容，请在决定后续分支前检查 `is_error`。函数返回前，必须等待所有子操作落定，或通过 `nexus.background({ operation_key, lifetime, wake })` 显式移交后台生命周期归属；此外还可通过 `nexus.join`、`nexus.cancel`、`nexus.steps` 与 `nexus.replace` 完成汇合等待、取消、原子批量追加步骤以及替换尚未启动的后续步骤。其他自定义 Agent 也可以用任意语言实现同一套语言无关的任务级子操作协议。

## 取消与停止 {#cancellation}

回复正常完成不等于停止。会话的 **Stop** 命令会一刀切断该会话下所有现存的执行归属方（包括更早轮次遗留的后台工作），并清除尚未消费的补充回执输入。派生子工作会顺着不可变的发送方 Run 与 Task 链路递归取消，无需重新校验调用方对子会话的访问权限。定时调度拥有独立的 `pause` 与 `cancel` 命令——停止会话当前的执行不会取消未来的定时触发。取消操作绝不会回滚 Runner 已经在外部环境中产生的副作用。

## 稍后等待已启动的工作 {#wait-for-existing-work-later}

`wait` 接受 `task`、可选的 `run_public_id`（默认为当前 Run）以及有限的 `timeout_ms`。它跟踪目标操作的逻辑结果：`delegate_task` 分支以其最终输出为准，`spawn` 则以其初始请求对应的那轮回复为准。等待超时或被取消仅结束当前的观察动作本身。如果某项工作流只需在用户主动询问时才汇报进展，可以用 `wait: false, wake: "passive"` 启动工作，记下返回的 Run 与任务键，稍后再在后续轮次中调用 `wait` 读取。
