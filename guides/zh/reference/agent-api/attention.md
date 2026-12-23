# Agent API v1：待处理关注项（attention）

成员平面上的 `attention` 集合列出调用者在可访问工作范围内等待决策或恢复的 Task。该端点遵循[通用鉴权、错误与分页契约](../agent-api.md)。

## 路由 {#routes}

```http
GET /agent_api/v1/attention
```

## 列出关注项 {#list-attention}

### 端点 {#endpoint}

```http
GET /agent_api/v1/attention
```

### 请求 {#request}

| 查询参数 | 含义 |
| --- | --- |
| `workspace_public_id` | 可选的可访问 Workspace UUID；省略时跨越所有可访问的 Workspace |
| `view` | `actionable`（默认）或 `following` |
| `after`、`limit`、`order` | 通用游标（keyset）分页参数 |

`actionable` 筛选可写的 Run。`following` 筛选可读的 Run，包括调用者无权修改的 Run。两种视图都不会扩大调用者的内容访问权限。已归档的 Workspace 仅会出现在 `following` 中。

队列包含处于活跃状态的审批请求、不带解决令牌（resolution token）且可由成员回答的提问（ask），以及需要裁决处理的未解决失败。已过期的挂起项、已清理执行明细的记录以及已被覆盖的工作均不包含在内。已被吸收（absorbed）的失败不包含在内，但需要修复的 Conversation 成本上限挂起除外。

### 响应 {#response}

`200` 返回 `items` 与 `pagination: {next_after}`。每个条目包含：

| 字段 | 含义 |
| --- | --- |
| `workspace_public_id` | Workspace UUID |
| `run_public_id` | Run UUID |
| `conversation_public_id` | 宿主 Conversation UUID；独立 Run 为 `null` |
| `task` | 来自 [Runs 参考文档](runs.md)的公开 Task 投影 |

游标按 Run UUID 与 Task key 排序。该响应是读取时刻的快照；提交命令时会重新检查访问权限、状态与截止时间。该队列按 Task 计数，不一定等于带有 `attention_reason` 的 Run 数量。

### 状态码 {#status-codes}

| 状态码 | 含义 |
| --- | --- |
| `200` | 返回当前分页数据 |
| `400` | 无效的 `view` 或分页参数 |
| `404` | 指定的 Workspace 不可访问或已删除 |

浏览器工作流请参阅[工作控制台指南](../../operate/work-console.md)，审批行为请参阅 [Run 审批规则](run-approval.md)。
