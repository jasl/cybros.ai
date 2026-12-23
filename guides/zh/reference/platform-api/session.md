# Platform API 登录会话（Session）

状态：已上线的 Platform API 资源。

单例资源 `/api/v1/session` 用于创建 `api` 类型的 Session、查看当前出示的 Session 以及将其吊销。API Session 是面向 `cmctl` 等客户端的交互式登录凭据。人类管理自动化流程可以使用为 `platform` 平面签发的个人访问令牌；其所有者必须保持为活跃的人类成员，访问管理员资源还额外要求当前具备 `owner` 或 `admin` 角色。[应用 OAuth](../oauth/application-login.md) 提供可续期的人类平台凭据，请通过 `/api/v1/profile` 查看该凭据；`/api/v1/session` 仅描述 Session 凭据。`member` 平面令牌无法调用本 API 家族。

API Session 自签发之时起具有固定的 30 天绝对生命周期。后续活动与读取操作绝不会延长该有效期。到达或超过 `expires_at` 后，即使底层存储清理尚未运行，该 Session 也立即停止通过认证，并不再出现在活跃会话列表中。

## 创建 API Session {#create-an-api-session}

### 端点 {#endpoint}

```http
POST /api/v1/session
```

当实例要求强制使用企业单点登录（SSO）时，该端点对所有邮箱地址均返回 `403 sso_required`。新的终端登录需改用浏览器设备码流程；已有 Session 仍保留其原有生命周期，并可继续查询或吊销。参阅[人类终端登录](../oauth/device-flow.md#human-terminal-login)。

在混合认证模式下，该端点无需预先认证。它会校验活跃人类成员的邮箱与当前密码，校验成功后创建一个 `api` 类型的 Session。

### 请求体参数 {#body-parameters}

| 参数 | 类型 | 说明 |
| --- | --- | --- |
| `email` | string | 必填，登录邮箱地址。 |
| `password` | string | 必填，当前密码。 |

未知邮箱地址、密码错误、非活跃成员以及缺失凭据值均返回完全相同的 `401 invalid_credentials` 响应。格式非法的凭据字符串（包括含有空字节 `\0` 的值）同样返回该响应。客户端必须在 JSON 请求体中同时发送这两个字段，且不得依赖更细粒度的请求结构差异。这是面向客户端的安全调用规范，而非另一套独立的参数解析栈：Nexus 保持使用 Rails 标准的合并请求参数机制，因此客户端有责任绝不将凭据放入查询字符串，也绝不同时在查询字符串和请求体中发送冲突的副本。

### 成功响应 {#success-response}

`201 Created` 仅在创建时一次性展示 Bearer 密钥明文：

```json
{
  "session": {
    "public_id": "01900000-0000-7000-8000-000000000001",
    "kind": "api",
    "expires_at": "2026-08-21T12:00:00Z"
  },
  "token": "sk-cybros-session-v1-lookup.secret",
  "token_type": "Bearer"
}
```

服务端仅保存令牌的查找标识符（lookup identifier）与加盐摘要，原始 `token` 在本次响应之后无法再次获取。请将 `session.public_id` 与凭据记录一并保存。如果令牌丢失，可按需创建新令牌替代，随后使用 **Settings → Sessions** 中显示的对应 Session ID 吊销丢失的旧 Session，而无需影响新创建的替代凭据。本单例 API 只能通过 `DELETE /api/v1/session` 吊销当前请求所出示的那枚 Bearer。客户端必须将整份响应视为敏感凭据材料，绝不能写入日志。

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `session.public_id` | UUIDv7 string | 新建 Session 的公开标识符。 |
| `session.kind` | string | 在此创建端点下固定为 `api`。 |
| `session.expires_at` | ISO8601 string | 固定绝对过期时间，为签发后 30 天。 |
| `token` | string | 仅展示一次的 Bearer 密钥明文，后续读取绝不会再次返回。 |
| `token_type` | string | 固定为 `Bearer`。 |

### 速率限制 {#rate-limit}

Session 创建使用 Rails 原生固定窗口限流器：首次尝试开启一个 3 分钟的时间窗口，同一源 IP 在窗口内最多允许 10 次尝试。在配额耗尽的窗口内继续尝试将返回：

```http
HTTP/1.1 429 Too Many Requests
Retry-After: 180
Content-Type: application/json
```

```json
{
  "error": {
    "code": "rate_limited",
    "message": "Too many requests"
  }
}
```

`Retry-After` 为客户端重试前必须等待的整秒数。上方示例数值仅供说明，客户端必须以实际收到的响应头为准。

### HTTP 响应状态码 {#http-response-status-codes}

| 状态码 | 错误码 | 说明 |
| --- | --- | --- |
| `201 Created` | — | API Session 已创建，并一次性返回其 Bearer 密钥。 |
| `400 Bad Request` | `bad_request` | 在控制器边界拦截的格式错误的 JSON。 |
| `401 Unauthorized` | `invalid_credentials` | 邮箱/密码认证失败，或该成员处于非活跃状态。 |
| `403 Forbidden` | `local_recovery_required` | 凭据本身有效，但对应 Identity 因等待部署级本地恢复而被围栏拦截，未创建 Session。 |
| `403 Forbidden` | `password_change_required` | 必须先在 Web 控制台修改临时密码，未创建 Session。 |
| `403 Forbidden` | `sso_required` | 当前要求企业单点登录，终端登录请改用浏览器设备码流程。 |
| `429 Too Many Requests` | `rate_limited` | 登录尝试次数已耗尽，响应中包含 `Retry-After`。 |

## 获取当前 Session {#get-the-current-session}

### 端点 {#endpoint-1}

```http
GET /api/v1/session
```

使用 API Session Bearer 或同源浏览器 Session Cookie 进行认证。若请求中携带了 `Authorization` 请求头，则以该请求头为唯一权威凭据：认证失败直接返回 `401`，绝不会回退使用浏览器 Cookie。成功响应返回 `200 OK`：

```json
{
  "session": {
    "public_id": "01900000-0000-7000-8000-000000000001",
    "kind": "api",
    "expires_at": "2026-08-21T12:00:00Z"
  }
}
```

使用浏览器 Cookie 时，`kind` 为 `browser`。读取本资源不会更新 Session 活跃状态、延长过期时间、轮换 Bearer、清理过期 Session 或执行外部 I/O。若请求使用成员访问令牌通过了认证，在本资源最终返回 `404` 之前，认证层仍可能按 API 索引页所述的有界采样机制更新 `last_used_at`。该端点没有资源专属的速率限制。

如果浏览器 Session 关联的 Identity 仍处于待修改密码状态，请求将返回 `401`；Platform JSON 响应绝不会重定向到 Web 修改密码页面。

无查询参数或请求体参数。

有效的 `platform` 平面成员访问令牌虽可通过 Platform API 家族的认证，但它并不代表一个 Session，因此本资源对该主体返回 `404 not_found`。

### HTTP 响应状态码 {#http-response-status-codes-1}

| 状态码 | 错误码 | 说明 |
| --- | --- | --- |
| `200 OK` | — | 返回当前 Session。 |
| `401 Unauthorized` | `unauthorized` | Session 凭据缺失、无效、已过期、已吊销、已被围栏拦截，或属于其他 API 家族。 |
| `404 Not Found` | `not_found` | 已通过认证的 Platform API 主体是成员访问令牌而非 Session。 |

## 吊销当前 API Session {#revoke-the-current-api-session}

### 端点 {#endpoint-2}

```http
DELETE /api/v1/session
```

必须使用待吊销的那枚 API Session Bearer 进行认证；此变更操作不接受浏览器 Cookie。成功后删除该 Session 并返回 `200 OK`：

```json
{
  "revoked": true
}
```

该 Bearer 会立即停止通过认证，因此使用同一 Bearer 重复发起请求将返回 `401 unauthorized`。有效的 `platform` 平面成员访问令牌并不代表一个 Session，会收到 `404 not_found`。

无查询参数或请求体参数。

### HTTP 响应状态码 {#http-response-status-codes-2}

| 状态码 | 错误码 | 说明 |
| --- | --- | --- |
| `200 OK` | — | 当前 API Session 已吊销。 |
| `401 Unauthorized` | `unauthorized` | API Session Bearer 缺失或不可用；浏览器 Cookie 无法授权此变更操作。 |
| `404 Not Found` | `not_found` | 已通过认证的 Platform API 主体是成员访问令牌而非 Session。 |
