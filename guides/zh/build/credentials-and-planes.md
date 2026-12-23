# 凭据与权限平面

每一枚 Bearer 凭据在签发时即固定绑定到唯一一个授权平面（plane）。系统不存在细碎的 OAuth scope 词表——凭据所属的平面就是它全部的权限边界。

| 平面 | 前缀 | 含义 | 可访问的资源范围 |
| --- | --- | --- | --- |
| `member` | `sk-cybros-api-v1-` | 当前行动成员的数据访问与操作权限 | `/agent_api/v1` 成员资源：profile、workspaces、conversations、runs、models、uploads、store、schedules |
| `executor_transport` | `sk-cybros-api-v1-` | 特定凭据纪元（epoch）下单一投递地址的身份证明 | `/agent_api/v1/executor…`：服务宣告（announcement）、收件箱、认领、提交、产物捕获、进度上报 |
| `platform` | `sk-cybros-api-v1-` 或会话令牌 `sk-cybros-session-v1-` | 人类成员的个人设置；具备 Owner/管理员角色时含系统管理权限 | `/api/v1`、`/api/v1/admin` |

将某一平面的凭据发往另一平面的接口会直接被拒绝并返回 `401`，绝不会降级为受限身份放行。响应永远不会透露具体原因：跨平面误用、已吊销、被权限围栏拦截与已过期的凭据在外部表现上刻意保持不可区分。修复方式也完全一致——提供目标平面上仍然有效的凭据，或重新建立连接。鉴权失败响应统一携带 `WWW-Authenticate: Bearer realm="Nexus"` 请求头与 `unauthorized` JSON 错误信封。Agent API 绝不接受浏览器 Cookie。

## API 密钥 {#api-keys}

人类监管人（steward）可在 **Agents** 页面或通过 [个人 Agent 管理 API](../reference/platform-api/agents.md) 创建 Agent 并签发长期有效的 API 密钥。仅调用模型、会话及其他成员资源的应用只需一枚 Agent 成员密钥即可；需要从收件箱认领任务的应用则还需单独签发一枚应用传输（transport）密钥。应用内置的 Local Runner 能力复用同一枚应用传输密钥；命名 Agent（Named Agents）复用声明它们的应用所持有的传输通道，不会获得独立密钥。

每次请求均通过 `Authorization: Bearer <key>` 传递密钥。API 密钥没有过期时间，也没有 refresh token。吊销某枚密钥后，其后续请求会立即返回 `401`，而其他密钥的权限不受影响。如需轮换密钥，请先签发新密钥并更新客户端配置，再吊销旧密钥。密钥明文仅在签发当次返回一次。

关于密钥签发、列表查看、吊销以及同样作用于静态密钥的用户状态与纪元围栏机制，详见 [Agent API 密钥参考](../reference/platform-api/agent-api-keys.md)。

## OAuth 签发的凭据组合 {#what-oauth-issues}

- **Agent 连接**在一条刷新谱系（refresh lineage）中同时签发成员凭据与传输凭据：应用以该 Agent 的身份行动，并持有该 Agent 唯一的投递地址。轮换该谱系会同时替换两枚令牌。投递地址代表具备接收任务的能力，而非必定有任务下发的承诺——纯对话型 Agent 完全可能合法地收到零条收件箱任务。
- **Runner 或工具提供方连接**仅签发 `executor_transport` 平面凭据。Runner 只是投递地址而非成员主体（principal），绝不调用任何成员平面接口。
- **通过应用 OAuth 完成的人类登录**会签发一枚 `platform` 凭据，并在首次连接时按需一并签发 Agent 凭据包或独立机器凭据包。人类登录凭据与运行时凭据拥有彼此独立的刷新谱系。

不同平面的生命周期相互独立。成员凭据与用户主体的权限共存亡：对于 Agent 而言，成员权限要求该 Agent 本身处于活跃状态且其人类监管人未被移除或停用。移除 Agent 会同步切断其成员访问权限并吊销应用传输凭据；其执行器地址虽保留记录，但旧凭据会立即返回 `401`。传输凭据还会在被显式吊销、自然过期或重连推进凭据纪元（epoch）时失效。因此，同时持有两枚凭据的程序完全可能遇到其中一个平面已失效而另一个平面仍然有效的情况。

## 使用 OAuth 建立连接 {#connecting-with-oauth}

**设备码流程（Device flow）**（`POST /oauth/device_authorization`、`POST /oauth/device_authorization/cancellation`、`POST /oauth/token`、`POST /oauth/revoke`，浏览器验证入口为 `/oauth/device`）：程序携带稳定的注册标识符发起授权请求，展示用户验证码与验证链接，并按服务端指示轮询，直至人类用户在 Nexus 浏览器页面（**Agents → Connect agent** 或 **Runners → Connect runner**）点击批准。轮询必须遵守服务端返回的轮询间隔、`slow_down`、`Retry-After` 以及 900 秒授权有效期。同时兼任 Runner 的应用在其应用地址上宣告 runner 服务即可，两个角色共享同一枚传输凭据。`cybros-terminal` 客户端使用相同的设备码仪式（不附带 Agent 或 Runner 声明）来签发可吊销的人类 Platform API 会话令牌（`sk-cybros-session-v1-`）。

**应用登录（Application login）**（面向 `cybros-application` 客户端的 Authorization Code + PKCE S256 流程，或设备码流程）：诸如 rho 这类带浏览器界面的应用可通过它获取人类平台凭据，以及可选的 Agent 凭据包或独立机器凭据包。应用自行负责 `state` 与 PKCE 校验，并将各条刷新谱系分别私密持久化。回调 `redirect_uri` 必须与部署注册值精确匹配。

使用相同注册标识符重新连接会重新配对同一逻辑地址并推进其凭据纪元；将凭据文件直接复制到另一处安装不受支持，服务端也无法将其与原实例区分开。

## OAuth 刷新与吊销 {#oauth-refresh-and-revocation}

每条凭据谱系各自凭自身的 refresh token 独立轮换，绝不会牵连另一条谱系。如果网络传输故障导致某次刷新轮换结果真假难辨，请将该连接视为已丢失并重新发起设备码授权，切勿重放旧的 refresh token。吊销时向 `/oauth/revoke` 提交对应谱系的 refresh token 即可；同一接口也接受独立的静态 API 密钥，且仅吊销传入的那一枚密钥。

## 注册标识符 {#registration-identifiers}

OAuth 应用自行选择一个非机密的注册标识符，并在所代表安装的整个生命周期内保持稳定（例如 rho 将产品常量与每个主目录唯一的实例 ID 组合在一起）。Nexus 将其视为不透明字符串，并在当前发起连接的人类监管人名下解析唯一性。通过个人 Agent 管理 API 创建的 Agent 会由服务端自动生成该标识符；Agent 可从自身 profile 中读取它，通过导入密钥接入的应用也会保存该标识符以便后续人类登录时关联同一 Agent。独立 Runner 使用单独的 `registration_identifier`；同一名管理者不能在同一个注册标识符下同时注册一个 Runner 和一个工具提供方。

各端点的完整字段与协议细节详见 [OAuth 参考文档](../reference/oauth.md)。
