# 受管 Runners

Platform API 暴露由当前人类成员管理的独立 Runner 与工具提供方（Tool provider）机器。请遵循[通用 Platform 认证契约](../platform-api.md)。管理视图范围涵盖已吊销的机器以及尚无可用凭据的机器。访问这些接口不会授予任务执行权限，也不会暴露其他人类成员管理的机器。

## 路由 {#routes}

```http
GET /api/v1/runners
GET /api/v1/runners/{id}
```

## 列出受管机器 {#list-managed-machines}

### 端点 {#endpoint}

```http
GET /api/v1/runners
```

### 请求 {#request}

| 查询参数 | 含义 |
| --- | --- |
| `kind` | 可选，取值为 `runner` 或 `tool_provider` |
| `status` | 可选，取值为 `active` 或 `revoked`；省略时同时包含两者 |
| `limit` | 每页数量，默认 25，最大 100 |
| `after` | 上一页返回的不透明游标 |
| `order` | 默认 `asc`，也可为 `desc` |

### 响应 {#response}

`200` 返回 `runners`、`pagination: {next_after}` 与 `measured_at`。各行按公开 UUID 排序，包含以下字段：

| 字段 | 含义 |
| --- | --- |
| `public_id`、`kind`、`display_name`、`status` | 机器身份与生命周期状态 |
| `manager_public_id` | 管理者人类成员的公开 UUID |
| `assignment_scope` | 当前分配作用域 |
| `service_roles` | 当前已宣告的服务角色列表 |
| `credential_readiness` | 当前凭据就绪状态 |
| `eligible_for_current_user` | 以当前请求人类成员身份执行任务时的可用资格 |
| `presence` | 当前观测到的在线状态 |
| `last_seen_at`、`connected_at` | 可为 `null` 的最近联系与连接时间戳 |
| `registered_at` | 机器记录的创建时间 |

分配作用域与凭据可用资格遵循[执行器契约](../agent-api/executor.md)。附带 Runner 能力的应用地址不属于独立受管机器，不会出现在本列表中。会话工作流在执行时会以实际回答的 Agent 身份单独校验可用资格。`presence` 仅供观测，不作为任务准入判定依据，也不代表任务执行必然成功。

### 状态码 {#status-codes}

`200` 返回分页结果。无效的过滤条件或分页参数返回 `400 parameter_invalid`。

## 读取单台受管机器 {#read-a-managed-machine}

### 端点 {#endpoint-1}

```http
GET /api/v1/runners/{id}
```

### 请求 {#request-1}

无请求体。`id` 为受管机器的公开 UUID。

### 响应 {#response-1}

`200` 返回 `runner` 与 `measured_at`。`runner` 除包含上方列表字段外，还包含按服务角色索引的 `services` 映射（内含工具、文档与环境元数据），结构与已保存的[服务宣告结构](../agent-api/executor.md)一致。这些读取操作只查询数据库快照，不发起任何网络探测；联系时间戳并非服务宣告专属的更新时间。

### 状态码 {#status-codes-1}

`200` 返回该受管机器。未知 UUID 或由其他人类成员管理的机器返回 `404 not_found`。
