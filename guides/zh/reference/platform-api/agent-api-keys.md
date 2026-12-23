# Agent API 密钥

这组人类个人设置接口用于为当前负责人（steward）名下的 Agent 或其应用地址签发长期有效的 API 密钥。认证遵循 [Platform API 契约](../platform-api.md)。每枚密钥固定绑定单一权限平面，无过期时间且无刷新令牌。Agent 运行时密钥无法调用这些管理路由。

## 路由 {#routes}

```http
GET /api/v1/agents/{agent_id}/api_keys
POST /api/v1/agents/{agent_id}/api_keys
POST /api/v1/agents/{agent_id}/api_keys/{key_id}/revocation
GET /api/v1/agents/{agent_id}/executor/api_keys
POST /api/v1/agents/{agent_id}/executor/api_keys
POST /api/v1/agents/{agent_id}/executor/api_keys/{key_id}/revocation
```

## 列出密钥 {#list-keys}

### 端点 {#endpoint}

```http
GET /api/v1/agents/{agent_id}/api_keys
GET /api/v1/agents/{agent_id}/executor/api_keys
```

### 请求 {#request}

使用与 [Agent 列表分页](agents.md#list-agents)相同的分页查询字段。路由本身决定了凭据所属主体与权限平面：

| 资源 | 权限平面 | 绑定对象 |
| --- | --- | --- |
| Agent `api_keys` | `member` | 该 Agent 的数据访问权限 |
| Agent `executor/api_keys` | `executor_transport` | 该 Agent 的应用地址及当前纪元（epoch） |
| 私有 Runner `api_keys` | `executor_transport` | 该 Runner 的地址及当前纪元（epoch） |

### 响应 {#response}

```json
{
  "api_keys": [
    {
      "public_id": "01900000-0000-7000-8000-000000000003",
      "name": "Production application",
      "note": null,
      "plane": "member",
      "created_at": "2026-10-14T00:00:00Z",
      "last_used_at": null,
      "revoked_at": null,
      "usable": true
    }
  ],
  "pagination": { "next_after": null }
}
```

列表仅包含静态 API 密钥，不包含 OAuth 凭据，且绝不返回密钥明文或摘要。`usable` 反映该密钥在当前所有权限围栏下的实际可用性：即使密钥自身的 `revoked_at` 为 `null`，它也可能因 Agent 被移除、连接被替换或纪元（epoch）推进而变为不可用。`last_used_at` 为采样观测时间戳，最多每小时更新一次，并非租约或过期时间。

### 状态码 {#status-codes}

`200` 返回当前分页结果。无效的分页参数返回 `400 parameter_invalid`。作用域内未查找到所属目标时返回 `404 not_found`。

## 签发密钥 {#issue-a-key}

### 端点 {#endpoint-1}

```http
POST /api/v1/agents/{agent_id}/api_keys
POST /api/v1/agents/{agent_id}/executor/api_keys
```

### 请求 {#request-1}

```json
{ "api_key": { "name": "Production application", "note": "Primary service" } }
```

`name` 为必填项，最长 160 个字符。`note` 为可选项，最长 2,000 个字符。权限平面与绑定关系由所调用的路由固定决定，调用方不可自行选择。命名 Agent 无法获取独立的 API 密钥。

签发第一枚应用传输密钥时会自动创建该 Agent 的应用地址；后续签发的密钥共享该地址当前的纪元（epoch）。创建新密钥不会轮换已有密钥、不会推进纪元，也不会吊销其他凭据。

### 响应 {#response-1}

```json
{
  "api_key": {
    "public_id": "01900000-0000-7000-8000-000000000003",
    "name": "Production application",
    "note": "Primary service",
    "plane": "member",
    "created_at": "2026-10-14T00:00:00Z",
    "last_used_at": null,
    "revoked_at": null,
    "usable": true
  },
  "secret": "sk-cybros-api-v1-…"
}
```

`201` 响应带有 `Cache-Control: no-store` 头。请在关闭本次响应前妥善私密保存 `secret`；Nexus 仅存储其加盐摘要，后续无法再次展示明文。使用时直接以 `Authorization: Bearer <secret>` 请求头出示即可。

### 状态码 {#status-codes-1}

`201` 成功签发密钥。缺少必填输入返回 `400 parameter_missing`；属性校验失败返回 `422 validation_failed`；签发权限已关闭时返回 `422 not_issuable`。作用域内未查找到目标返回 `404 not_found`。密钥签发限流为每位人类成员每 3 分钟最多 10 次请求；触发限流时返回 `429 rate_limited` 并附带 `Retry-After` 头。

## 吊销密钥 {#revoke-a-key}

### 端点 {#endpoint-2}

```http
POST /api/v1/agents/{agent_id}/api_keys/{key_id}/revocation
POST /api/v1/agents/{agent_id}/executor/api_keys/{key_id}/revocation
```

### 请求 {#request-2}

无请求体。`key_id` 为密钥元数据记录的公开 UUID。

### 响应 {#response-2}

返回 `204` 及空响应体。后续携带此密钥发起的请求均返回 `401`。其他密钥与执行器地址保持不变。对同一枚仍保留元数据的密钥重复执行吊销命令仍返回成功。

应用程序也可以通过现有的 [`POST /oauth/revoke`](../oauth/device-flow.md#post-oauthrevoke) 端点主动吊销自己持有的密钥。静态密钥没有刷新令牌族，因此该端点同样仅吊销所出示的那枚密钥。

### 状态码 {#status-codes-2}

`204` 完成吊销。作用域内未查找到所属主体或目标密钥时返回 `404 not_found`。

## 权限生命周期 {#authority-lifecycle}

移除 Agent 与吊销整个连接都会通过现有的 User 权限代数（authority generation）围栏拦截成员密钥；应用传输密钥还同时受执行器纪元（epoch）约束。恢复 Agent 不会复活旧密钥。通过 OAuth 建立替代连接时，也会一并拦截此前的静态成员密钥与应用传输凭据。独立 Runner 的密钥遵循该 Runner 自身的生命周期。

HTTP 认证会在每次请求时检查这些权限围栏。已被接受的在途请求仍可按原有契约执行完毕；长连接传输订阅也会周期性重新校验权限。吊销密钥并不会回滚已完成的外部副作用，也不会取消所有已被接受的任务。
