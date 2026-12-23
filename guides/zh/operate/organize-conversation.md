# 整理与归档会话

使用 Nexus 浏览器控制台重命名或归档 Conversation，并查阅其中已保存的候选回答与分支。请打开目标工作区并在左侧栏选择 **Conversations** 进入目标会话。在会话页首展开 **管理**，可修改标题、归档或恢复会话。管理操作要求对该 Conversation 拥有完整权限（`full`）且所在 Workspace 可写。

## 修改会话标题 {#change-the-title}

点击 **Edit title**，输入新标题并保存。将标题留空并保存可恢复为未命名展示状态。标题最长支持 255 个字符。

如果在表单打开期间有其他并发修改抢先落地，Nexus 会保留你正在编辑的草稿，并同时展示最新的标题与版本号。请核对最新值、勾选确认框后再次保存；若期间再次发生并发写入，则需再次核对确认。对于已归档的 Conversation，必须先恢复后才能修改标题。

## 归档与恢复 {#archive-and-restore}

点击 **Archive conversation** 并核对确认提示。归档根会话会连同其整个子智能体（Subagent）会话树一并归档，并丢弃其所有侧边分支（Side）同时停止这些侧边分支上未完成的工作。普通会话分支（branch）各自保有独立的归档状态。子智能体会话与侧边分支均不支持单独通过此操作归档。

归档不会停止已被接受的常规工作：正在运行的 Run、已排队的输入、审批、追问表单以及必要的结果投递均可继续完成。归档后的 Conversation 依然可读、可导出，但不再接受新的输入。只要所在 Workspace 仍处于可写状态，已归档会话中依然可以使用 [**Stop conversation work**](work-console.md#stop-conversation-work)；若你希望同时终止存量执行，请单独执行并确认该停止操作。

在会话列表中通过归档状态筛选器找到已归档会话，点击 **Restore conversation** 即可恢复。恢复操作会重新打开其关联的子智能体会话树，但不会找回此前已被丢弃的侧边分支。从筛选列表进入详情页时，会话页面会保留返回原筛选视图的导航链接。

## 浏览候选回答与分支 {#read-candidates-and-branches}

打开任意 Turn 的候选列表，点击 **Open this candidate** 即可阅读该候选的精确回答内容；浏览历史候选不会改变当前激活的选中项。关联链接区域会列出你有权读取的子会话、普通分支与侧边分支，并对每项资源按当前访问权限独立鉴权。

重新生成回答（regeneration）、切换当前激活候选以及创建分支均属于客户端应用或 SDK 操作。[会话契约](../reference/agent-api/conversations.md)与[轮次契约](../reference/agent-api/conversation-turns.md)定义了它们的快照边界、准入条件、幂等性与执行影响；Nexus 内核完整承载这些底层机制，但不在浏览器控制台中提供对应的创作表单。

## 下一步 {#next}

- [查看与取消排队输入](read-conversation-inputs.md)
- [查看并恢复运行工作](work-console.md)
- [恢复会话成本上限挂起](recover-conversation-cost.md)
