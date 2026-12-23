# Agent 设置

这组人类个人设置接口用于查看当前人类成员所负责（stewarded）的 Agent，并管理其名下的独立 Agent。它们遵循 [Platform API 认证契约](../platform-api.md)。即使具备 `owner` 或管理员身份，也无法通过这些路由管理其他人类成员名下的 Agent。读取路由同时包含配对 Agent 与命名 Agent。当共享服务关系保持有效时，命名 Agent 复用其声明方 Agent 的应用地址；但它们已保存的配置与提示词文档仍归各自独立所有。创建、凭据签发与生命周期命令仅适用于独立 Agent。

## 路由 {#routes}

```http
GET /api/v1/agents
POST /api/v1/agents
GET /api/v1/agents/{agent_id}
GET /api/v1/agents/{agent_id}/configuration
PUT /api/v1/agents/{agent_id}/cost_limit
POST /api/v1/agents/{agent_id}/connection_revocation
POST /api/v1/agents/{agent_id}/removal
POST /api/v1/agents/{agent_id}/restoration
```

## 列出 Agent {#list-agents}

### 端点 {#endpoint}

```http
GET /api/v1/agents
```

### 请求 {#request}

| 查询字段 | 含义 |
| --- | --- |
| `limit` | 每页数量，默认 25，最大 100 |
| `after` | 上一页返回的不透明游标 `pagination.next_after` |
| `order` | 默认 `asc`，也可为 `desc`；继续翻页时须保持一致 |

结果行按公开 UUID 排序。嵌套的 API 密钥列表与私有 Runner 列表同样采用这套分页语法。

### 响应 {#response}

```json
{
  "agents": [
    {
      "public_id": "01900000-0000-7000-8000-000000000001",
      "handle": "lark",
      "display_name": "Notes assistant",
      "status": "active",
      "agent_identifier": "01900000-0000-7000-8000-000000000002",
      "named_agent_scope": null,
      "description": null,
      "derived_from_public_id": null
    }
  ],
  "pagination": { "next_after": null }
}
```

`agent_identifier` 是不透明的非机密注册标识符。应用程序在导入 API 密钥后使用应用 OAuth 登录时会保留该标识符以选中同一 Agent。它不是凭据，也不授予任何访问权限。`status` 为 `active` 或 `removed`。已永久清除的 Agent 不会出现在列表中，其公开 UUID 在这些路由上返回 `404 not_found`。`named_agent_scope`、`description` 与 `derived_from_public_id` 均可为 `null`；最后一个字段用于标识命名 Agent 定义所属的声明方 Agent。

### 状态码 {#status-codes}

`200` 返回当前分页结果。无效的分页参数返回 `400 parameter_invalid`。

## 创建 Agent {#create-an-agent}

### 端点 {#endpoint-1}

```http
POST /api/v1/agents
```

### 请求 {#request-1}

```json
{ "agent": { "display_name": "Notes assistant" } }
```

当前人类成员将成为该 Agent 的负责人（steward）。Nexus 自动生成其公开 UUID、`handle` 与注册标识符。创建操作无需经过 OAuth 授权流程，也不会创建执行器地址或凭据。

### 响应 {#response-1}

返回 `201` 与 `{ "agent": { "…": "…" } }`，字段同上方列表项。如需调用 Agent API，请签发一枚[成员 API 密钥](agent-api-keys.md)。签发应用传输密钥时会在需要时自动创建应用地址。

### 状态码 {#status-codes-1}

`201` 成功创建 Agent。缺少必填输入返回 `400 parameter_missing`；属性校验失败返回 `422 validation_failed`。

## 读取单个 Agent {#read-an-agent}

### 端点 {#endpoint-2}

```http
GET /api/v1/agents/{agent_id}
```

### 请求 {#request-2}

无请求体。路由参数指定归属当前人类负责人的 Agent 公开 UUID。

### 响应 {#response-2}

返回 `200` 与 `{ "agent": { "…": "…" } }`，包含列表中的所有字段以及可为 `null` 的 `application_connection`。连接对象包含 `executor_public_id`、`owner_agent_public_id`、`status`、`credential_readiness`、`presence`、`last_seen_at` 与 `connected_at`，其中最后两个时间戳可为 `null`。命名 Agent 的连接归属于其声明方 Agent。处于已移除或其他不满足资格状态的主体在此投影中没有可用的共享连接。凭据就绪度（`credential_readiness`）与在线状态（`presence`）是两个彼此独立的事实，二者均不证明实际请求已成功执行。

### 状态码 {#status-codes-2}

`200` 返回该 Agent。未知 UUID 或归属其他负责人的 Agent 返回 `404 not_found`。

## 读取已保存配置 {#read-saved-configuration}

### 端点 {#endpoint-3}

```http
GET /api/v1/agents/{agent_id}/configuration
```

### 请求 {#request-3}

无请求体。当前人类成员必须是该配对 Agent 或命名 Agent 的负责人。已移除的 Agent 仍可查看其已保存配置。

### 响应 {#response-3}

`200` 返回包含基础身份字段的 `agent`、`configuration`、`prompt_documents`、`agent_updated_at` 与 `measured_at`。`configuration` 使用[档案配置声明结构](../agent-api/profile-configuration.md)。`prompt_documents` 仅包含该 Agent 自身的 `system_prompt` 与 `summarizer`，采用[提示词文档结构](../agent-api/profile-prompt-documents.md)。

这里返回的是已保存的静态声明，不会组装特定 Workspace 的请求、不会读取私有记忆笔记，也不会继承声明方 Agent 的提示词。当前不可用的模型仍可能保留在声明中。`agent_updated_at` 是底层 User 记录的更新时间，并非专门针对配置的版本号或时间戳。

配置声明的写入由应用程序通过 Agent API 完成；本 Platform 投影在同一数据库快照内一并读取配置及其自有提示词文档。

### 状态码 {#status-codes-3}

`200` 返回配置声明。作用域内未查找到目标时返回 `404 not_found`。

## 吊销连接 {#revoke-a-connection}

### 端点 {#endpoint-4}

```http
POST /api/v1/agents/{agent_id}/connection_revocation
```

### 请求 {#request-4}

无请求体。

### 响应 {#response-4}

返回 `200` 及该 Agent。此操作会以权限围栏拦截该 Agent 现有的全部成员凭据，吊销其应用地址及所有 OAuth 刷新令牌族（refresh lineages），同时保留 Agent 身份本身。对于尚未创建应用地址的纯成员平面 Agent 同样可执行该命令。独立的私有 Runner 凭据保持独立、不受影响。后续重新连接时可签发新密钥；吊销之后新建的应用地址将获得新的公开 UUID。

### 状态码 {#status-codes-4}

`200` 返回该 Agent。作用域内未查找到目标时返回 `404 not_found`。

## 移除 Agent {#remove-an-agent}

### 端点 {#endpoint-5}

```http
POST /api/v1/agents/{agent_id}/removal
```

### 请求 {#request-5}

无请求体。

### 响应 {#response-5}

返回 `200`，其中 Agent 的状态变为 `removed`。移除操作会立即通过权限围栏拦截成员凭据并推进应用执行器纪元（epoch）；关联的在途工作通过异步清理流程停止。应用地址本身予以保留。独立 Runner 保留各自的地址与凭据。详细的权限切断与清理规则见 [Agent 生命周期契约](../agent-api/profile.md)。

### 状态码 {#status-codes-5}

`200` 返回该 Agent。作用域内未查找到目标返回 `404 not_found`；被拒绝的生命周期转换返回 `422` 及对应的领域错误码。

## 恢复 Agent {#restore-an-agent}

### 端点 {#endpoint-6}

```http
POST /api/v1/agents/{agent_id}/restoration
```

### 请求 {#request-6}

无请求体。

### 响应 {#response-6}

返回 `200` 及已恢复的 Agent。其公开身份保持不变。恢复操作不会复活旧凭据，也不会继续已停止的工作；请重新签发新密钥或完成新的 OAuth 连接。

### 状态码 {#status-codes-6}

`200` 返回该 Agent。作用域内未查找到目标返回 `404 not_found`；被拒绝的生命周期转换返回 `422` 及对应的领域错误码。
