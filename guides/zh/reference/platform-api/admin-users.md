# Platform API 管理员用户管理

状态：已上线的 Platform API 资源。

系统管理权限归人类成员所有。本资源支持活跃的 `owner` 或管理员查看各人类账号的汇总模型消耗、设置或清除独立费用限额（支持 `monthly` 按月自动重置与 `total` 累计总额两种模式），以及执行成员移除。如需在浏览器中管理，请打开 **Administration → Users** 或 **Administration → Usage**。

## 路由 {#routes}

```http
GET /api/v1/admin/users
GET /api/v1/admin/users/{public_id}
PUT /api/v1/admin/users/{user_public_id}/cost_limit
POST /api/v1/admin/users/{user_public_id}/removal
```

## 列出人类用户与用量 {#list-human-users-and-usage}

### 端点 {#list-endpoint}

```http
GET /api/v1/admin/users
```

按游标分页（`limit`、`after`）返回人类成员列表，包含该账号（含其本人及名下所有托管 Agent）在当前 UTC 自然月、最近 7 天及累计全周期的宏观消耗统计，以及当前配置的 `cost_limit` 与 `cost_limit_period`（`monthly | total`）。绝不暴露任何会话内容。

## 读取单个人类用户与用量 {#read-a-human-user-and-usage}

### 端点 {#show-endpoint}

```http
GET /api/v1/admin/users/{public_id}
```

返回 `{ "user": { public_id, kind, handle, display_name, email, role, status, cost_limit, cost_limit_period, cost_limit_reached, usage, created_at } }`。

## 更新人类用户的独立费用限额 {#update-a-human-users-cost-limit}

### 端点 {#cost-limit-endpoint}

```http
PUT /api/v1/admin/users/{user_public_id}/cost_limit
```

设置或清除该账号的独立花费上限：

```json
{
  "cost_limit": {
    "amount": "50.0",
    "period": "monthly"
  }
}
```

传入 `"amount": null` 表示清除限额（不限额）。`period` 支持 `"monthly"`（每月 1 日 `00:00 UTC` 自动重置）或 `"total"`（累计总上限）。仅安装实例 `owner` 本人可以修改 `owner` 账号的限额（其他管理员调用返回 `403 installation_owner_protected`）。若尚未配置账户费用单位时设置非空限额，返回 `422 cost_unit_unconfigured`。

## 移除成员 {#remove-a-member}

### 端点 {#endpoint}

```http
POST /api/v1/admin/users/{user_public_id}/removal
```

`{user_public_id}` 为目标成员的 UUIDv7 公开 ID。目标可以是当前已认证人类成员所属 Account 内的任意人类 User 或 Agent User；系统内置的合成系统用户永远不可访问。注：各语言类型化 SDK 有意不包含此管理员移除端点（由 `cmctl` 承载）。

### 认证 {#authentication}

接受 `api` 类型的 Session Bearer（`sk-cybros-session-v1-*`）或人类 `platform` 平面 `AccessToken`。已认证主体必须是当前处于活跃状态的人类 `owner` 或 `admin`。Agent 成员、执行器/任务凭据、`member` 平面令牌以及已被降级的 `platform` 令牌均返回 `401`；非安全写请求绝不会回退使用浏览器 Cookie。

### 状态码映射 {#status-mapping}

| 条件 | HTTP 响应 |
| --- | --- |
| 成功移除 | `200`，返回 `{"user": {public_id, kind, role, status, display_name}}` |
| 非人类、执行器、`member` 平面或已降级的 Bearer | `401 unauthorized` |
| 已认证人类成员当前不具备活跃的 `owner`/`admin` 角色 | `403 administrator_required` |
| 非 `owner` 的管理员尝试移除自己 | `403 user_not_administrable` |
| 其他管理员尝试移除 Account `owner` | `403 installation_owner_protected` |
| Account `owner` 尝试移除自己 | `409 installation_owner` |
| 目标仍拥有未墓碑化的 Workspace | `409 workspace_ownership_transfer_required` |
| 移除该成员会导致系统无人可管 | `409 last_active_admin` |
| 目标已处于移除状态 | `409 user_not_active` |
| 目标不在当前 Account 作用域内 | `404 not_found` |

该命令不接受 `Idempotency-Key` 请求头：它是一个基于目标当前状态的生命周期命令，其明确分类的返回结果本身即定义了重试行为。
