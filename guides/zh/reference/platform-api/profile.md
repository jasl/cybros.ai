# Platform API 个人资料（Profile）

状态：已上线的 Platform API 资源。

Platform API 个人资料资源用于标识当前操作的 Account 成员，并指明所出示凭据的权限平面。它不会暴露邮箱地址、内部数据库 ID、原始凭据、摘要值或 Session ID。

## 获取当前个人资料 {#get-the-current-profile}

### 端点 {#endpoint}

```http
GET /api/v1/profile
```

### 认证 {#authentication}

该端点接受以下凭据：

- `api` 类型的 Session Bearer；
- 同源浏览器 Session Cookie；或
- `platform` 平面的成员访问令牌（前提是其所属成员仍为活跃的人类成员）。

`member` 平面的访问令牌属于 Agent API 家族，在此会返回 `401`。角色降级会移除管理员权限，但仍保留普通人类个人资料的访问权。处于已暂停、已移除、已吊销、已过期或已被权限围栏拦截状态的凭据，在下一次请求时会返回 `401`。若请求携带了 `Authorization` 请求头，则以该请求头为唯一权威凭据：一旦认证失败，端点直接返回 `401`，绝不会回退使用浏览器 Cookie；仅当请求未携带 `Authorization` 请求头时才会检查浏览器 Cookie。关联 Identity 仍要求修改密码的浏览器 Session 同样返回 `401`；Platform JSON 响应绝不会重定向到 Web 修改密码页面。

无查询参数或请求体参数。

### 响应 {#response}

对于 Session 主体，`credential_plane` 为 `null`：

```json
{
  "member": {
    "public_id": "01900000-0000-7000-8000-000000000002",
    "kind": "human",
    "role": "member"
  },
  "credential_plane": null
}
```

对于 `platform` 平面的成员访问令牌：

```json
{
  "member": {
    "public_id": "01900000-0000-7000-8000-000000000003",
    "kind": "human",
    "role": "admin"
  },
  "credential_plane": "platform"
}
```

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `member.public_id` | UUIDv7 string | 当前操作成员的公开标识符。 |
| `member.kind` | string | `human`；本 API 家族仅接受人类主体。 |
| `member.role` | string | 当前成员角色：`owner`、`admin` 或 `member`。 |
| `credential_plane` | string 或 `null` | 访问令牌主体在签发时冻结的权限平面（此处为 `platform`）；Session 主体为 `null`。 |

此 `GET` 请求没有端点专属的速率限制。其资源操作本身纯属观测性质，但成员访问令牌认证成功后，最多每小时采样刷新一次该令牌非权威的 `last_used_at` 时间戳。它不会延长或轮换凭据、访问外部服务、刷新任何其他投影或触发后台任务。任何写操作都不得将这份组合响应当作当前状态前置条件；各命令端点必须自行评估各自的权限。

### HTTP 响应状态码 {#http-response-status-codes}

| 状态码 | 错误码 | 说明 |
| --- | --- | --- |
| `200 OK` | — | 成功返回个人资料。 |
| `401 Unauthorized` | `unauthorized` | 凭据缺失、无效、不可用，或不被 Platform API 家族接受。 |
