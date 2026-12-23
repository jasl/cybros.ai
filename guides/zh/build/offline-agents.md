# 在应用离线期间运行 Agent

提交请求的应用进程退出后，Nexus 依然可以独立推进并完成已受理的会话。模型轮次、工具等待、审批挂起、上下文压缩、图像生成与定时调度均由 Nexus 托管。当你的应用只是提交并观察工作的客户端、而非执行链路本身所依赖的执行器时，即可采用这一模式。

## 1. 选择独立的执行服务 {#1-select-independent-execution-services}

通过 Agent 的[配置声明](agents-and-configuration.md)选择所需工具。你启用的每项能力决定了哪些服务必须保持在线：

| 能力 | 需保持在线的服务 |
| --- | --- |
| 模型轮次、内核工具与内核上下文压缩 | Nexus、其后台工作进程以及所选模型供应商 |
| 文件、Shell 及其他 Runner 工具 | 所选的独立 Runner |
| Nexus 托管的 HTTP MCP 工具 | 人类监管人名下的 MCP 连接及对应远程服务 |
| 应用自托管工具或生命周期钩子 | 承载该执行器的应用进程 |
| rho Code Mode | 在整个调用期间保持运行的 rho JavaScript VM |
| `rho run --until` | rho 的续跑观察器（continuation observer） |

独立 Runner 是对执行器协议的独立实现。Ruby 应用可将 `rho-env` 嵌入自有宿主进程中；该 gem 不提供独立 CLI，而 rho 始终以完整应用形态运行。独立 Runner 持有专属的执行器传输凭据，不需要应用的成员凭据。即便应用进程处于离线状态，该 Agent 依然是一个有效的成员身份，保留其正常的工作区访问权限与各项授权。

[内嵌在 Agent 进程中的内置 Runner](../runners/index.md#implement-a-runner-in-your-agent) 仍然要求承载它的宿主进程保持在线；将该服务嵌入提交请求的进程中，并不能让工具在该进程退出后继续执行。

## 2. 捕获执行期设置 {#2-capture-execution-settings}

请使用 `compaction_policy: {mode: "kernel"}`。该策略可指定摘要模型，并可通过 `summarizer` 提示词文档自定义摘要指令。摘要过程由 Nexus 直接执行，无需回调外部摘要工具；省略该文档时默认采用内核内置指令。

如需生成图片，请声明 `nexus.image.generate` 与 `image_model`。如需允许模型自行编排后续定时任务，请声明 `nexus.schedules.read` 与 `nexus.schedules.manage`。这些[内核工具](../reference/kernel-tools.md)会复用当前执行所捕获的权限，并将结果直接持久化在 Nexus 中。

如果需要在请求准入时立即冻结完整配置，请传入内联 `agent_configuration`。未传内联配置时，普通输入会在物化（materialization）阶段捕获回答方 Agent 当时的常驻声明。定时任务则会保留创建时捕获的声明供后续每次触发复用。对于周期性巡检任务，设置 `wake: "passive"` 可在每次检查正常完成时仅记录结果而不唤醒父会话模型；一旦某次巡检发现异常，子会话仍可主动请求父会话模型介入响应。详见[静默监控](schedules.md#quiet-monitoring)。

## 3. 单次提交并妥善保存回执 {#3-submit-once-and-retain-the-receipt}

使用持久化的幂等键，通过常规 SDK 或 HTTP 输入接口提交一次请求，并将返回的输入 UUID 连同所属 Workspace UUID 与 Conversation UUID 一起保存。随后提交进程即可安全退出，无需等待工具或模型调用结束。

[HTTP MCP 智能体实战](http-mcp-agent.md#3-submit-once-and-save-the-input-uuid)展示了完整的提交逻辑与精确绑定单个输入的观察器实现。同一观察器同样适用于 Runner 工具与内核工具。应用重新上线连接后，只需解析该输入的 materialization，并沿着其原始候选回答与自动回退链继续跟踪即可；切勿因为观察连接曾经断开而重复提交新输入。

## 4. 恢复依赖应用进程的工作 {#4-recover-work-that-needs-the-application}

已配对的 Agent 在进程退出后仍保留其成员身份与执行器地址。应用执行器在任务截止时间前重新上线后，仍可读取其 HTTP 收件箱并认领已派发的应用任务；不依赖它的其他 Run 则可在 Nexus 或独立执行器上持续运行。

若截止时间已过，请通过成员 API 读取原始 Task 与 Run。未被认领的调用、或已认领但副作用属性（effect profile）声明为可重放的调用，会以 `timed_out` 状态与 `tool_timeout` 错误结案；已认领且副作用不可重放的调用，则会以 `uncertain` 状态与 `tool_uncertain` 错误结案。针对后者，请先核查外部系统实际状态，再决定是否重试该调用。详见[执行器超时机制](../reference/agent-api/executor-inbox.md#expiry)。

对于必须成功的应用步骤，请在编排时显式指定 `on_failure: "halt"`（生命周期钩子默认已采用此策略）。待其他独立工作收敛后，Run 会停在 `needs_attention` 等待处理。恢复应用执行器后，使用原始 Run 与任务键（task key）对该步骤发起 `retry`，或在人工核查后选择 `abandon` 放弃该未决失败。重试会保留已完成的兄弟步骤结果，并为新一次尝试重新校验审批规则。定时调度的子会话也可通过同样方式恢复并向原父会话回传结果。模型自主发起的工具调用通常采用 `absorb`，将错误作为工具结果交还模型决定下一步动作。详见[失败策略](../reference/agent-api/run-statuses.md#failure-policies)。

## 5. 处理人工决策与执行结果 {#5-handle-decisions-and-results}

在应用离线期间，工具审批与人工追问（`ask`）都会作为持久化等待状态保留在内核中。另一个具备权限的前端界面可直接通过成员平面的决策接口完成审批或作答；原应用恢复后再继续观察同一次执行即可，观察器本身不会额外追加模型轮次或工具结果。

[单会话成本上限](usage-and-cost.md#limit-one-conversations-cost)同样可能在应用离线期间挂起计费任务。具备权限的成员调高限额并显式重试该任务后，重新接入原始执行即可，已完成的工具不会重复运行。

应用自有的协同检查点可使用显式的[无期限编排提问（indefinite authored ask）](../reference/agent-api/run-steps.md)。rho 的 Until 模式正是基于此机制实现的：在其续跑观察器离线期间，已完成的检查结果会稳妥保留；恢复后直接推进原有的等待节点，而不会重跑已通过的检查。在此期间会话的 Stop 操作依然有效，后续工具执行也仍受常规授权与审批约束。

最终回复文本与附件可直接从保留的执行结果中读取。图像生成工具会直接产出上传文件链接，无需应用下载后再重新上传。定时任务则会独立派发子会话执行，并通过内核结果回执（kernel result mail）将原始答案送回父会话。

这一机制并不会将 rho 的本地集成迁入 Nexus：由 rho 进程提供的扩展工具、委托式上下文压缩回调以及生命周期钩子仍然需要对应的执行器在线，后台记忆审阅同样属于应用侧工作。请仅在确实适合保持在线的场景下选用这些特性。

## 下一步 {#next}

- [审批模式与规则](approvals-and-rules.md)
- [定时调度与静默监控](schedules.md)
- [持久事件与实时流](events-and-streaming.md)
