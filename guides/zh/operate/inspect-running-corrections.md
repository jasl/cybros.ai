# 审阅运行中介入指令

打开某个会话 Run 的 **Text corrections** 页面，即可查看固定绑定到该次执行的等待中修正文本（running corrections）。客户端应用与 SDK 通过[会话输入 API](../reference/agent-api/conversation-inputs.md) 提交修正指令并指定或提前其介入时机；Nexus 浏览器控制台提供查阅与取消功能。独立 Run（standalone Run）与侧边分支（Side）Run 不提供此浏览器修正列表。

## 管理等待中的修正指令 {#manage-waiting-corrections}

该分页列表仅包含精确绑定到当前 Run 的修正项，不包含普通排队输入或未绑定特定 Run 的介入消息（unpinned steers）。点开任意条目可查看其正文与设定的介入时机。在条目仍处于等待状态时点击 **Cancel correction** 可将其移除；如果内核已抢先消费处理了该条目，页面会如实展示现有处理证据，而不会声称取消成功。

取消修正要求拥有该 Conversation 的写入权限且所在 Workspace 可写。对该会话拥有完整权限（`full`）的成员可以取消同一会话中其他成员提交的修正。已归档的 Conversation 允许查阅，但不允许取消。

已经发出的模型请求不会被回滚改写。即便应用选择了立即提前处理，也不会自动恢复已暂停的 Run、重试已失败的 Task 或批准挂起等待审批的操作；工具任务始终保留其原有的执行归属。

## 追踪处理证据 {#follow-the-evidence}

| 页面状态 | 证明的事实 |
| --- | --- |
| Waiting | 该精确目标 Input 仍在等待当前 Run 消费 |
| Added to a model request | 保留的事件记录指明了该 Input、所属 Run 以及消费它的模型 Task |
| Canceled | 保留的取消事件指明了该 Input 与目标 Run |
| Processing result unknown | 当前数据行与保留期内的事件均不足以确认最终去向 |

受理记录本身仅证明输入已被接受。等待行在被消费或被取消后都会从等待队列中移除，因此仅凭“不再等待”无法区分两者。取消证据不记录具体操作者或原因；Run 结束时同样会自动取消尚未消费的修正项。

**Added to a model request** 仅证明该文本已被编入某次模型请求，并不证明模型遵从了该指令、该次模型请求最终成功或回答已完成投递。当页面提供关联链接时，可点开消费它的具体 Task、原始 Run 或候选回答进一步核实；即使后来切换了激活候选，这些链接仍指向最初的那次执行。候选回答层面的附加文本只是聚合视图，并非永久性的逐条输入回执。

事件流条目在 30 天后过期清理。证据过期缺失后状态会保持未知，页面绝不会重发文本。执行明细按保留期回收后将无法查看底层步骤，但 Run 保留的概览信息依然可读，详见[保留策略、用量与预算总览](retention-usage-budgets.md)。

## 下一步 {#next}

- [查看并恢复运行工作](work-console.md)
- [查看与取消排队输入](read-conversation-inputs.md)
- [会话事件与实时流参考](../reference/agent-api/conversation-feeds.md)
