# OAuth 与设备码流程

Nexus 作为授权服务器（Authorization Server），面向三个公开的第一方客户端签发凭据。

| 客户端（`client_id`） | 签发内容 | 适用调用方 |
| --- | --- | --- |
| `cybros-application` | 人类 `platform` 平面凭据；首次连接时还可一并签发应用的 Agent 凭据包及可选的 Runner 凭据包 | 带浏览器界面的完整智能体应用（如 rho） |
| `cybros-first-party-connector` | 仅签发 Agent、Runner 或工具提供方（tool provider）凭据 | 无需人类平台登录态的纯运行时连接器与独立执行器 |
| `cybros-terminal` | 可吊销的人类 Platform API 登录会话（`sk-cybros-session-v1-`），不包含任何 Agent 或 Runner 声明 | 人类运维终端工具（如 `cmctl`） |

## 端点总览 {#endpoints}

```http
GET  /oauth/authorize
POST /oauth/token
POST /oauth/device_authorization
POST /oauth/device_authorization/cancellation
POST /oauth/revoke
GET  /oauth/device                   # the human's verification page
```

## 应用登录（Application login） {#application-login}

**带 PKCE S256 的授权码模式（Authorization Code）。** `GET /oauth/authorize` 接受 `client_id=cybros-application`、`response_type=code`、`redirect_uri`、`state`、`code_challenge`、`code_challenge_method=S256`、可选 `scope=application`、`connection_mode=connect|login`（默认 `connect`）以及 Agent 或机器分支对应的注册字段。批准授权要求具备有效的 Nexus 人类浏览器登录会话，Bearer 令牌无法替代浏览器审批。授权码有效期 5 分钟，仅限单次使用，并与客户端、回调地址、PKCE 质询值及获批生效结果严格绑定。

`POST /oauth/token` 携带 `grant_type=authorization_code`、`client_id`、`code`、`redirect_uri` 与 `code_verifier`，成功时返回 `access_token`、`token_type: "Bearer"`、`plane: "platform"`、`expires_in`、`refresh_token`、`scope: "application"` 与 `user: { public_id, display_name, role }`。首次连接（`connect`）会在 `agent` 下嵌套返回 Agent 凭据包、在 `runner` 下嵌套返回可选 Runner 凭据包；仅登录模式（`connection_mode=login`）在核验当前实例归属无误后仅返回人类平台凭据链。

**面向应用客户端的设备码流程。** `POST /oauth/device_authorization` 接受相同的客户端 ID、`scope`、`connection_mode` 与注册字段，返回设备码（`device_code`）、用户验证码（`user_code`）、验证页面 URL、15 分钟有效期与轮询间隔。在账户尚未完成首次初始化前，该接口返回 `409 initialization_required` 与 `initialization_uri`，需先完成首次启动引导后再重新发起。

对于浏览器授权码流程，若访问时 Nexus 尚未初始化，授权页会保留经校验的授权请求并自动进入首次启动创建所有者页面；创建首个所有者后会自动登录并无缝继续刚才的授权请求。

## 设备连接（Device connection） {#device-connection}

使用 `client_id=cybros-first-party-connector` 调用 `POST /oauth/device_authorization`，请求体须精确匹配以下两个互斥分支之一：

| 分支 | 注册字段 | 签发凭据 |
| --- | --- | --- |
| A — agent | `agent_identifier`, `agent_display_name`, `executor_display_name` | 一枚成员平面凭据 + 一枚执行器传输平面凭据 |
| B — machine | `registration_identifier`, `runner_display_name`, 可选 `executor_kind: "tool_provider"` | 仅一枚执行器传输平面凭据 |

人类用户在 Nexus 浏览器中打开验证地址（对应 **Agents → Connect agent** 或 **Runners → Connect runner**），核对屏幕上的验证码并点击批准。全新独立机器注册会在该页面选择分配作用域（`user_private` 或 `account_wide`）；已有活跃注册重新配对则沿用已存储的作用域。若当前登录人类并非该 Agent 实例既有的负责人（steward），授权会在签发任何凭据前直接被拒绝。

客户端通过 `POST /oauth/token` 携带 `grant_type=urn:ietf:params:oauth:grant-type:device_code` 轮询结果，严格遵守返回的轮询间隔、`slow_down`、`Retry-After` 以及 900 秒总截止时间。当客户端主动放弃自己仍持有的未决设备授权时，可调用 `POST /oauth/device_authorization/cancellation` 向 Nexus 确认竞态胜负：若取消获胜（`canceled`），即可安全停止轮询并丢弃上下文；若消费已获胜（`consumed`），则必须继续完成令牌接收并采纳签发的凭据。

## 刷新轮换与吊销 {#refresh-and-revocation}

`POST /oauth/token` 携带 `grant_type=refresh_token` 每次仅轮换单条凭据链（lineage），并仅返回该条链的新令牌对。人类、Agent 与 Runner 三条凭据链各自独立轮换，互不耦合。向 `POST /oauth/revoke` 提交某条链的刷新令牌即可终止整条凭据链。使用相同的实例标识符重新完成连接会就地重新配对（re-pair）该逻辑地址并推进其 `credential_epoch`，从而立即围栏废止上一代连接持有的全部凭据。

## 部署环境变量配置 {#deployment-settings}

| 环境变量 | 含义 |
| --- | --- |
| `NEXUS_OAUTH_REDIRECT_URIS` | 可选 JSON 字符串数组，精确列出允许的回调 URL，配置后将整体替换默认允许回环地址、`localhost`、私有 IPv4 与 IPv6 唯一本地地址任意合法端口 `/auth/callback` 的默认策略 |
| `NEXUS_OAUTH_ALLOW_HTTP` | 允许在默认本地/内网地址范围之外使用已在白名单中显式注册的 HTTP 回调地址；不会放宽 PKCE、`state`、单次授权码或精确回调匹配要求 |
| `NEXUS_SETUP_SECRET` | 可选；设置后要求在首次启动创建首个所有者时验证该私密安装密钥 |

正式生产环境应部署在 HTTPS 之上。访问令牌前缀统一为 `sk-cybros-api-v1-`，API Session 前缀统一为 `sk-cybros-session-v1-`；原始密钥明文绝不会出现在服务端日志或管理查询输出中。

## 详细协议契约 {#the-contracts}

- [应用登录（Application login）](oauth/application-login.md) — `cybros-application` 客户端契约：授权请求、授权码交换、设备码流程、令牌续期、退出登录、部署源策略与首次启动衔接。
- [设备码流程（Device flow）](oauth/device-flow.md) — `cybros-first-party-connector` 与 `cybros-terminal` 客户端契约：三类注册分支、机器侧取消、令牌签发与刷新、吊销、浏览器侧批准仪式、错误码限流与客户端实现要求。
