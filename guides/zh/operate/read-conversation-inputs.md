# 查看与取消排队输入

打开目标工作区，在左侧栏选择 **Conversations** 并进入目标 Conversation，即可查看已受理的输入（Input）及其保留的执行结果。提交新请求以及编辑输入文本或附件，均由客户端应用或 SDK 通过[会话输入 API](../reference/agent-api/conversation-inputs.md) 完成。

## 审阅待处理输入 {#review-pending-inputs}

打开 **Pending inputs**。该分页列表会展示当前排队中（queued）与被阻塞（blocked）的输入，包括提交作者、回答 Agent、计划投递时间以及阻塞原因。设定了未来投递时间的延迟输入会一直等待至目标时间；定向发往某个活跃执行的介入消息则会随该执行一并展示。

打开单条输入即可跟踪其状态并下载保留的附件。一旦该输入物化（materialized）为实际轮次，页面就会绑定并追踪它最初生成的 Turn 与候选回答——即使后续激活了其他候选回答也不受影响。无需启动 Run 的直接回复同样可以拥有候选回答。

## 取消待处理输入 {#cancel-an-input}

在符合条件的待处理或被阻塞输入上点击 **Cancel pending input**。该操作仅取消这条输入本身；其所属的定时调度（Schedule）以及已经启动的执行均保持各自状态不变。如果输入在取消落地前已抢先完成物化，页面会直接跳转跟踪原生成结果，而不会谎称取消成功。若需停止已在运行的工作，请使用会话级的 [**Stop conversation work**](work-console.md#stop-conversation-work)，或在具体 Run 页面点击 **Stop** 停止该次执行及其名下工作。

已归档的 Workspace 仅允许读取。已归档 Conversation 中的待处理输入仍可查阅，但如需取消，必须先恢复该 Conversation。由内核自动投递的输入（kernel-created inputs）无法通过此操作取消。执行取消要求对该 Conversation 拥有完整权限（`full`）；只读权限与管理员身份均不会赋予额外的命令权限。

## 下一步 {#next}

- [整理与归档会话](organize-conversation.md)
- [审阅运行中介入指令](inspect-running-corrections.md)
- [管理定时任务与结果](schedules.md)
