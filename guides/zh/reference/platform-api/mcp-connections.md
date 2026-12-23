---
title: "MCP 连接"
description: "管理人类所有的 HTTP MCP 服务账户、凭据与已保存工具目录。"
---

# MCP 连接

每条连接归属单一人类成员所有，绑定一个固定的 HTTP MCP 端点与外部服务账户。只有连接所有者本人可以管理该连接；管理员身份不会赋予访问其他人类成员连接的权限。认证遵循 [Platform 认证契约](../platform-api.md)。Nexus 控制台在 Settings → MCP connections 下提供完全一致的管理操作。

## 路由 {#routes}

```http
GET /api/v1/mcp_connections
POST /api/v1/mcp_connections
GET /api/v1/mcp_connections/{public_id}
PATCH /api/v1/mcp_connections/{public_id}
PUT /api/v1/mcp_connections/{public_id}/credential
DELETE /api/v1/mcp_connections/{public_id}/credential
POST /api/v1/mcp_connections/{public_id}/catalog_refresh
POST /api/v1/mcp_connections/{public_id}/authorization
```

## 列出连接 {#list}

### 端点 {#endpoint}

`GET /api/v1/mcp_connections`

### 请求 {#request}

`limit` 默认为 25，取值范围 1–100；`after` 用于继续翻阅不透明游标。`order` 默认为 `asc`，也可为 `desc`，按连接 UUID 排序；游标会绑定其生成时的排序方向。仅返回当前已认证人类成员自己的连接。

### 响应 {#response}

返回 `200 {mcp_connections: [...], pagination: {next_after: null}}`。每行均采用下文“读取连接”所示的表示结构。列表为空时同样返回成功。`GET` 仅读取已保存状态，绝不会发起远程工具发现请求。

### 状态码 {#status-codes}

成功返回 `200`；分页参数非法返回 `400 parameter_invalid`；缺少受接受的 Platform 权限返回 `401 unauthorized`。

## 读取连接 {#read}

### 端点 {#endpoint-1}

`GET /api/v1/mcp_connections/{public_id}`

### 请求 {#request-1}

目标连接必须归属当前已认证的人类成员。

### 响应 {#response-1}

```json
{
  "mcp_connection": {
    "public_id": "01900000-0000-7000-8000-000000000091",
    "name": "Work documents",
    "account_label": "Company account",
    "endpoint_url": "https://tools.example/mcp",
    "auth_type": "bearer",
    "enabled": true,
    "available": true,
    "credential_configured": true,
    "authorization_status": "not_applicable",
    "authorization_expires_at": null,
    "tools": [],
    "catalog_refreshed_at": null,
    "lock_version": 0
  }
}
```

`tools` 为完整已保存的工具目录：每个条目包含 `name`、`description`、`input_schema`，并可包含 `output_schema` 与 `annotations`。连接所有者名下的活跃 Agent 通过当前的负责人（steward）关系直接使用这些连接，无需逐 Agent 单独授权，也没有连接级别的工具白名单。令牌为只写（write-only）字段。当 `auth_type: "none"` 时，`credential_configured` 同样为 `true`。`account_label` 是可选的非机密账户说明文本，会在审批界面一并展示。

`authorization_status` 描述已保存的 OAuth 状态。读取操作绝不会访问外部服务或刷新凭据。当外部服务返回了访问令牌过期时间时，`authorization_expires_at` 为已保存访问令牌的过期时间，否则为 `null`。

| 状态 | 含义 |
| --- | --- |
| `not_applicable` | 该连接无需认证或使用静态 Bearer 令牌。 |
| `not_authorized` | 使用前需先完成该 OAuth 服务的授权。 |
| `pending` | 浏览器授权流程正在进行中。 |
| `authorized` | 访问令牌当前可用，或可通过已保存的刷新令牌续期。 |
| `refreshing` | Nexus 正在续期访问令牌。 |
| `reauthorization_required` | 需要重新发起一次新的浏览器授权。 |

### 状态码 {#status-codes-1}

成功返回 `200`；缺少 Platform 权限返回 `401 unauthorized`；连接不存在或归属其他所有者返回 `404 not_found`。

## 创建连接 {#create}

### 端点 {#endpoint-2}

`POST /api/v1/mcp_connections`

### 请求 {#request-2}

```json
{
  "mcp_connection": {
    "name": "Work documents",
    "account_label": "Company account",
    "endpoint_url": "https://tools.example/mcp",
    "auth_type": "bearer",
    "bearer_token": "<service token>",
    "enabled": true
  }
}
```

`name` 为必填项，最长 100 个字符。`account_label` 为可选项，最长 256 个字符。`auth_type` 可取 `none`、`bearer` 或 `oauth`；仅 Bearer 连接接受 `bearer_token`，其长度不超过 4096 个字符，且不得包含 CR、LF 或 NUL 字符。`endpoint_url` 必须是受支持的公网 HTTP(S) 目标地址，最大不超过 8192 字节；内网或私有环境中的 MCP 服务仍可通过 Runner 或工具提供方接入。

新建连接的初始工具目录为空。创建过程不执行任何远程网络 IO；在将工具选入执行配置之前，请先执行目录刷新以发现远程工具。端点地址与认证类型创建后不可修改：如需切换外部服务账户，必须新建一条连接；同一外部账户下的 Bearer 令牌轮换请使用下文的凭据轮换操作。对于 `oauth` 连接，创建时请省略 `bearer_token`，先在浏览器中完成服务授权，再刷新发现其工具目录；创建连接本身不会自动启动授权流程。

### 响应 {#response-2}

返回 `201` 及已保存的 `mcp_connection` 表示结构。请保存返回的公开 UUID。

### 状态码 {#status-codes-2}

成功返回 `201`；缺少根参数对象返回 `400 parameter_missing`；未认证返回 `401 unauthorized`；配置参数校验失败返回 `422 validation_failed`。

## 更新连接 {#update}

### 端点 {#endpoint-3}

`PATCH /api/v1/mcp_connections/{public_id}`

### 请求 {#request-3}

```json
{
  "mcp_connection": {
    "lock_version": 0,
    "name": "Work documents",
    "account_label": "Company account",
    "enabled": true
  }
}
```

请一并提交当前的 `lock_version` 以及需要更新的字段。禁用连接会阻止所有使用该连接的 Agent 启动新的工具调用。单个 Agent 层面的连接与工具取舍由应用程序自身的预设（Presets）管理。修改连接名称或账户说明不会影响已接受路由对同一连接 UUID 的绑定。

### 响应 {#response-3}

返回 `200` 及已保存的连接表示与更新后的 `lock_version`。

### 状态码 {#status-codes-3}

成功返回 `200`；缺少版本号或版本号格式非法返回 `400 parameter_missing` 或 `parameter_invalid`；未认证返回 `401 unauthorized`；未找到返回 `404 not_found`；并发编辑冲突返回 `409 stale_object`；字段校验失败返回 `422 validation_failed`。

## 轮换凭据 {#rotate-a-credential}

### 端点 {#endpoint-4}

`PUT /api/v1/mcp_connections/{public_id}/credential`

### 请求 {#request-4}

`{"credential":{"lock_version":1,"bearer_token":"<new service token>"}}`

此操作用于在同一外部账户下轮换 Bearer 令牌。Nexus 信任连接所有者对外部账户的归属声明，仅凭一枚 Bearer 本身无法证明外部账户身份。此接口不是账户切换操作，也不会变更工具或 Agent 授权范围。

### 响应 {#response-4}

返回 `200` 及不含机密字段的连接表示。令牌经加密存储，绝不会在响应中返回。尚未启动的工具调用在执行时会读取轮换后的最新凭据。

### 状态码 {#status-codes-4}

`200`；`400 parameter_missing` 或 `parameter_invalid`；`401 unauthorized`；`404 not_found`；`409 stale_object`；令牌格式非法返回 `422 validation_failed`，非 Bearer 认证类型的连接返回 `422 credential_not_applicable`。

## 清除凭据 {#clear-a-credential}

### 端点 {#endpoint-5}

`DELETE /api/v1/mcp_connections/{public_id}/credential`

### 请求 {#request-5}

`{"command":{"lock_version":2}}`

清除操作会移除本地保存的 Bearer 或 OAuth 凭据，并取消进行中的待处理 OAuth 流程；迟到的授权回调或刷新响应无法恢复已被清除的凭据。此操作不会在远端外部服务侧吊销访问权限，如需远端吊销请前往对应外部服务的账户设置。

### 响应 {#response-5}

返回 `200` 及连接表示。重新启用连接不会找回已清除的令牌。无认证（`none`）连接没有可清除的令牌，如需停用请直接禁用连接。

### 状态码 {#status-codes-5}

`200`；`400 parameter_missing` 或 `parameter_invalid`；`401 unauthorized`；`404 not_found`；`409 stale_object`；无认证连接返回 `422 credential_not_applicable`。

## 授权服务 {#authorize-a-service}

### 端点 {#endpoint-6}

`POST /api/v1/mcp_connections/{public_id}/authorization`

### 请求 {#request-6}

`{"command":{"lock_version":3}}`

该连接必须采用 `oauth` 认证、处于启用状态，且归属当前已认证的人类成员。Nexus 会发现远端服务的授权元数据，并准备一次带 PKCE 的浏览器授权。显式发起新授权会取代此前未完成的待处理授权。远端服务必须支持与 Issuer 绑定的已保存客户端注册，或支持公开授权码客户端的动态客户端注册；若不支持，请求将直接失败且不会写入任何凭据。

### 响应 {#response-6}

```json
{
  "authorization": {
    "connection_public_id": "01900000-0000-7000-8000-000000000091",
    "authorization_url": "https://service.example/authorize?state=opaque",
    "expires_at": "2026-10-15T12:00:00Z"
  }
}
```

`200` 返回不透明的浏览器跳转 URL 以及本次待处理授权的过期时间。请在浏览器中打开该 URL 并完成外部服务的同意授权页。授权回调会返回 Nexus Settings，并要求浏览器中存在连接所有者本人的登录会话（支持以同一所有者身份重新登录）；仅凭 Platform Bearer 无法完成浏览器回调。完成后请重新读取该连接以查看其最新保存的状态。该响应不缓存，且不包含任何远端访问令牌或刷新令牌。

Nexus 全权负责令牌交换与自动续期。SDK 仅暴露此命令与强类型状态字段，不参与交换或存储远端凭据。令牌过期且无续期权限、授权被拒或令牌交换结果不确定时，均需重新发起浏览器授权。Nexus 绝不会为了修复认证失败而自动重试工具调用。

### 状态码 {#status-codes-6}

`200`；`400 parameter_missing` 或 `parameter_invalid`；`401 unauthorized`；连接已禁用或所有者非活跃时返回 `403 not_authorized`；`404 not_found`；`409 stale_object`；`422 credential_not_applicable`、`authorization_pending`、`reauthorization_required`、`authorization_failed` 或 `authorization_timeout`；每位人类成员每分钟发起超过 10 次后返回 `429 rate_limited`。

## 刷新目录 {#refresh-a-catalog}

### 端点 {#endpoint-7}

`POST /api/v1/mcp_connections/{public_id}/catalog_refresh`

### 请求 {#request-7}

`{"command":{"lock_version":4}}`

该命令会显式发起远程网络 IO，总超时上限为 20 秒。完整的有界 `tools/list` 分页结果会统一校验并原子发布；任一分页失败都不会发布部分目录。工具发现最多接受 16 页、单次游标最大 4096 字节，且归一化后的完整工具目录总大小须符合现有的 1 MiB 工具定义上限。新发现的工具会立即可供连接所有者的 Agent 在后续执行中选用；`rho` 预设默认启用这些新工具（除非禁用了整条连接或排除了具体工具名）。已捕获冻结的在途执行保留其原有的工具集合。若刷新期间发生了并发配置修改，并发修改优先，过期的发现结果会被丢弃。对于 OAuth 连接，Nexus 会在拉取目录前先解析或续期凭据；内部令牌续期不会递增管理版本号，也不会使本次目录刷新命令自身的发布失效。

### 响应 {#response-7}

返回 `200` 及已保存的工具目录、刷新时间戳与更新后的 `lock_version`。

### 状态码 {#status-codes-7}

`200`；`400 parameter_missing` 或 `parameter_invalid`；`401 unauthorized`；OAuth 连接处于禁用状态时返回 `403 not_authorized`；`404 not_found`；`409 stale_object`；`422 missing_credential`、`discovery_failed`、`authorization_pending`、`reauthorization_required`、`authorization_failed`、`authorization_timeout` 或 `validation_failed`；每位人类成员每分钟刷新超过 10 次后返回 `429 rate_limited`。

## 生命周期与 SDK 支持 {#lifecycle-and-support}

MCP 连接不设删除、转移或归档操作。如需停止后续使用，请禁用连接，并可按需清除凭据。连接所有者被暂停（suspended）时会阻止启动新的调用，恢复活跃后已启用的连接重新可用；所有者被移除（removed）时连接会被禁用，且恢复该成员不会重新启用这些连接。转移 Agent 的负责人（steward）会切换该 Agent 可用的连接目录，并阻止其继续使用原负责人的连接启动新调用。已经启动的工具调用遵循原有的 `ToolTask` 结算流程，在连接被禁用或吊销后仍可能产生外部副作用。禁用连接同时会取消未完成的 OAuth 流程：如果刷新请求可能已经消耗了单次刷新令牌，重新启用后必须重新完成浏览器授权；否则禁用操作会保留已保存的凭据与工具目录。

关于工具选择、审批机制、受支持的协议版本、不确定执行结果与返回内容处理规则，请参阅 [Agent MCP 连接](../agent-api/mcp-connections.md)。Ruby SDK 通过 `platform.mcp_connections` 提供 `list`、`fetch`、`create`、`update`、`start_authorization`、`refresh_catalog`、`rotate_credential` 与 `clear_credential` 方法。所有写操作均需传入最近读取到的版本号，SDK 不会自动重试发生版本冲突（stale）的写入。
