# Nexus 应用登录（Application login）

公开第一方客户端 `cybros-application` 以 Nexus 作为授权服务器。带 PKCE S256 的授权码模式（Authorization Code）面向浏览器应用；设备码流程（Device Flow）面向需要输入用户验证码的终端与跨设备浏览器场景。两种模式都会签发人类 `platform` 平面凭据，并可在同一次授权操作中一并完成应用所属 Agent 及可选内置 Runner 的配对连接。对于仅需获取 Agent 或执行器凭据而无需人类平台登录态的集成，原有的 `cybros-first-party-connector` 客户端及其[设备码连接](device-flow.md)依然完整保留。

## 权限范围与实例归属 {#authority-and-instance-ownership}

系统默认使用唯一粗粒度作用域 `application`，覆盖该人类成员常规的 `/api/v1` 个人设置权限；访问 `/api/v1/admin` 则在每次请求时实时校验该人类当前是否具备 `owner` 或 `admin` 角色，不设独立的管理员 OAuth `scope`。账号暂停、移除、安全恢复围栏以及令牌吊销均会立即使凭据失效。Agent 凭据永远无法调用这些人类平台 API。此外，人类应用登录凭据链还会记录其获批绑定的 Agent 或 Runner 实例：如果后续管理员将该 Agent 转移给另一位人类负责人（steward），原人类持有的应用访问令牌与刷新链会立即被服务端围栏拦截，绝不依赖 rho 本地在客户端缓存或自行推断归属关系。

`agent_identifier` 是由应用预先生成并持久保存的不透明稳定程序实例标识符（例如 `rho.<instance_id>`）。Nexus 按 `(account_id, agent_identifier)` 维护全账户唯一索引（含已移除的 Profile）。由该实例既有的同一位人类负责人发起授权会直接复用原 Profile；若换用另一位人类账号尝试授权，Nexus 会在签发任何人类、Agent 或 Runner 凭据之前直接拒绝。退出登录、更换新浏览器会话或变更管理员角色，都不会将已有实例的所有权转移给其他人类用户。这一唯一定向归属规则对连接器客户端（`cybros-first-party-connector`）发起的 Agent 连接同样适用。

首次连接模式（`connection_mode=connect`）会在一次批准后同时签发彼此独立的凭据链（lineages）：

- 一对用于人类登录态与平台设置访问的人类 `platform` 访问令牌/刷新令牌。
- 一套附带独立刷新令牌的 Agent 成员平面与应用执行器传输平面凭据包。
- （按需请求时）一对附带独立刷新令牌的 Runner 传输平面凭据。

纯 Runner 应用也可直接使用机器注册分支结构；此时 Runner 仅作为任务投递地址，而非人类或 Agent 主体。

对于已经完成配对连接的运行中实例，`connection_mode=login` 会核验当前登录人类是否为该实例的合法所有者，通过后**仅签发人类平台凭据链**——它不会重新配对执行器、不会推进 `credential_epoch`，也不会打断正在运行的任务。客户端根据本地实时连接状态自动选择 `connect` 或 `login`，无需用户手动区分。

## 浏览器流程与首次启动 {#browser-flow-and-first-boot}

1. rho 启动后对外提供包含 **Connect to Nexus** 按钮的公开引导页。
2. 浏览器生成随机 `state`、PKCE S256 `code_challenge`，携带符合部署白名单策略的 rho 回调地址发起授权跳转。
3. 若目标 Nexus 实例尚未完成首次初始化，Nexus 会在服务端安全保存已通过校验的内部授权目标地址，并打开首次启动（first boot）创建所有者页面。默认套件允许能够访问该未初始化实例的访客直接创建首个所有者账号，无需额外输入安装密钥；运维人员也可显式配置 `NEXUS_SETUP_SECRET` 强制要求验证私密安装密钥（rho 的公开连接响应绝不会包含或代填该密钥）。
4. 首次启动创建首个所有者后，Nexus 会自动为该人类建立登录会话，并直接恢复回到刚才挂起的授权确认页，无需输入第二遍密码。
5. 点击批准后，Nexus 将单次有效的授权码（`code`）与原始 `state` 重定向回 rho。rho 核对本地发起记录并使用 PKCE `code_verifier` 换取令牌，先将各条独立凭据链安全落盘，再向当前浏览器签发一枚独立的本地会话 Bearer。

发起连接前 Nexus 必须已处于运行可访问状态；网络连接失败不等于账户未初始化。模型与供应商配置可以在连接登录成功后再行设置，不会阻塞配对流程。

### 授权请求 {#authorization-request}

`GET /oauth/authorize` 接受参数：`client_id=cybros-application`、`response_type=code`、`redirect_uri`、`state`、`code_challenge`、`code_challenge_method=S256`、可选 `scope=application` 以及 `connection_mode=connect|login`（默认 `connect`）。实例注册字段沿用与连接器客户端[设备授权起点](device-flow.md#post-oauthdevice_authorization)完全相同的互斥 Agent 分支或机器分支结构。应用可在连接建立后通过其既有应用地址宣告内置 Runner 服务能力。混传 Agent 与机器字段以及已废弃的 `assignment_agent_public_id` 选择器均会被直接拒绝。独立机器注册请求继续保留浏览器端的人类私有（`user_private`）或全账户共享（`account_wide`）作用域选择。

Nexus 在使用回调地址前会先严格校验其合法性。点击批准必须依赖有效的 Nexus 人类浏览器 Session，任何 Bearer 令牌都无法替代浏览器交互审批。授权确认页禁止缓存，并设置 `Referrer-Policy: same-origin`：既保留同源原生表单 `POST` 所需的 Origin/Referer 以通过 Rails CSRF 校验，又防止授权 URL 泄露给任何跨源站点。包括完成初始化或通过 Turbo 登录后跳转在内，进入授权确认页始终执行完整文档导航（full document navigation），确保浏览器在提交同意表单前已应用该响应策略。授权码有效期为 5 分钟、仅限单次兑换，且严格绑定客户端 ID、回调 URI、PKCE 质询值与获批生效结果；错误的 `code_verifier`、篡改回调地址或重放授权码均无法换取凭据。

### 授权码交换 {#code-exchange}

`POST /oauth/token` 接受参数：`grant_type=authorization_code`、`client_id=cybros-application`、`code`、`redirect_uri` 与 `code_verifier`。请求编码、`Cache-Control: no-store` 响应头以及错误封装格式均遵循[连接器协议](device-flow.md)的统一规范。

成功响应顶层包含：`access_token`、`token_type: "Bearer"`、`plane: "platform"`、`expires_in`、`refresh_token`、`scope: "application"` 与 `user: { public_id, display_name, role }`；若为 Agent 连接还会额外标明 `agent_public_id`。首次连接（`connect`）会在 `agent` 字段下嵌套返回 Agent 的完整凭据包，并在请求了独立 Runner 时于 `runner` 字段下嵌套返回 Runner 凭据包；纯登录（`login`）响应则省略运行时凭据包。这些凭据分别代表不同主体与平面，客户端必须将它们隔离存储并各自独立刷新。

## 设备码流程（Device Flow） {#device-flow}

`POST /oauth/device_authorization` 使用 `client_id=cybros-application` 及相同的 `scope`、`connection_mode` 与注册字段。正常响应返回设备码、用户验证码、验证地址、15 分钟有效期与轮询间隔。人类用户在浏览器中打开 Nexus 登录并批准后，rho 使用 `grant_type=urn:ietf:params:oauth:grant-type:device_code` 轮询 `/oauth/token`；轮询成功返回与授权码交换完全一致的人类顶层凭据封装及可选运行时凭据包。

若账户尚未完成首次初始化，发起设备授权会直接返回 `409`，携带 `error: "initialization_required"` 与不含任何安装密钥的 `initialization_uri`。请先引导用户完成 Nexus 首次启动，再显式重新发起设备码流程——切勿将未初始化响应视作待审批的挂起授权，也切勿在等待期间循环创建新授权。设备码流程完全通过轮询收尾，无需回调 rho 地址。

## 续期、退出登录与本地存储 {#renewal-logout-and-local-storage}

人类刷新令牌通过向 `/oauth/token` 发送 `grant_type=refresh_token` 与 `client_id=cybros-application` 完成轮换，成功时仅返回新的人类访问/刷新令牌对与用户资料摘要。Agent 与 Runner 凭据链则通过各自既有的凭据管理器独立轮换（凡由该应用授权签发的凭据链，刷新时均传 `client_id=cybros-application`）。吊销令牌统一调用 `/oauth/revoke`。

rho 将人类平台登录凭据保存在独立的本地私密会话状态中，与 Agent 成员/执行器凭据金库物理隔离。浏览器端 `sessionStorage` 仅保存 rho 本地会话 Bearer 与待完成的登录状态机，绝不存放 Nexus 令牌。rho 守护进程通过 `/api/v1/profile` 实时核验人类权限（`/api/v1/session` 专属于 API Session 资源，不能用于 OAuth 身份核验）。同一浏览器的这枚人类平台凭据同时用于驱动 rho 内置的 Nexus 设置代理接口 `POST /nexus/request`（例如发送 `{ "method": "GET", "path": "/api/v1/profile" }`，写操作附带 `body`），原样透传 Nexus 返回的状态码与响应体，由 Nexus 对每项资源执行实时权限判定。在 rho 中退出登录会立即吊销该人类凭据链与本地浏览器会话，而后台 Agent 与 Runner 继续使用各自独立的凭据正常运行。

实例配对与打开 WebUI 页面是两道彼此独立的门禁：一旦 rho 完成配对，`webui_access` 设置决定浏览器打开 rho 页面前需要满足什么条件——`open` 表示无需验证，`password` 表示验证 rho 自身的页面解锁密码（通过 `POST /auth/unlock` 提交 `{"password"}`；在已认证页面通过 `POST /auth/password` 设置或清除），`nexus` 表示要求完成 Nexus 登录；未显式设置时，绑定回环地址默认采用 `open`，绑定其他网络地址默认要求 `nexus`。仅通过解锁密码建立的会话不持有任何人类平台凭据：`GET /auth/status` 会报告 `session: "unlock"` 且无 `human` 字段，此时调用 Nexus 设置代理会返回 `human_login_required`，直至该浏览器完成 Nexus 登录（任何门禁模式下均支持随时执行 Nexus 登录）。

## 部署源（Origins）与 HTTP 策略 {#deployment-origins-and-http}

默认回调白名单策略信任部署所在的本地与局域网环境：允许回环地址、`localhost`、私有 IPv4 网段（`10.0.0.0/8`、`172.16.0.0/12`、`192.168.0.0/16`）以及 IPv6 唯一本地地址（`fc00::/7`）上任意合法端口的 HTTP 或 HTTPS `/auth/callback` 地址。这一默认策略使 Nexus 与智能体应用可以直接部署在同一局域网的不同主机上。所有回调地址一律禁止包含用户信息（userinfo）、查询参数（query）或锚点片段（fragment）；除 `localhost` 外的其他域名不会被自动解析或默认放行。

`NEXUS_OAUTH_REDIRECT_URIS` 是可选的精确允许回调 URL JSON 数组。一旦配置该变量，就会整体替换上述默认内网策略——因此既可用于收紧访问范围，也可用于放行正式自定义域名或公网 HTTPS 源。即使显式注册，所有回调地址依然禁止携带 userinfo 与 fragment。回环地址与内网私有 IP 上的 HTTP 回调无需额外开关；其他显式注册的非内网 HTTP 回调则必须额外设置 `NEXUS_OAUTH_ALLOW_HTTP=true`。

HTTPS 提供传输层加密保护，而局域网明文 HTTP 默认不具备传输加密；但无论哪种传输协议，每枚授权码都依然严格绑定精确匹配的获准回调地址与 PKCE 校验器，`state` 校验、显式同意与单次兑换约束丝毫不会放宽。设备码流程同样需要通过受适当保护的网络连接访问 Nexus。

rho 明确区分三个地址配置：容器/内网间通信的内部 Nexus 地址（`RHO_NEXUS_URL`）、供用户浏览器跳转访问的公开 Nexus 地址（`RHO_NEXUS_PUBLIC_URL`）以及供用户浏览器打开的公开 rho 地址（`RHO_PUBLIC_URL`）。在典型的局域网组合部署中，三者可分别为 `http://nexus`、`http://10.0.0.115:3300` 与 `http://10.0.0.115:7777`。普通用户直接在浏览器打开公开 rho 地址即可使用；SSH 端口转发仅作为可选部署手段。

## 安全边界验证 {#boundary-verification}

在首次初始化完成前，默认部署允许能够网络访问到 Nexus 的访客直接创建首个所有者；一旦账户创建成功，该首次启动入口即永久关闭。若运维人员配置了 `NEXUS_SETUP_SECRET`，首次启动将强制校验该私密密钥，缺失或错误的密钥无法创建所有者（默认套件安装器不会自动生成或强制启用该可选密钥）。

人类登录凭据以及既有 Agent/Runner 的归属权全程受授权协议保护：未认证的局域网浏览器虽然可以打开 rho 公开页并发起一次 OAuth 尝试，但在未完成自己发起的完整授权闭环前无法获取任何可用会话；另一位已登录 Nexus 的人类用户即使使用相同的实例标识符发起请求，也无法抢占认领已有实例；攻击者即便截获单次授权码，在没有本地私密 PKCE `code_verifier` 的情况下也无法兑换令牌。自动化测试完整覆盖了默认首次启动、可选安装密钥拦截、错误回调/校验器拒绝、授权码重放拦截、跨人类抢占拒绝、已吊销刷新令牌拦截、普通成员权限边界以及管理员实时降权即时生效。部署运维人员与用户主动安装的应用本身属于受信任方，本契约不引入宿主机远程证明（attestation）或同进程隔离机制。
