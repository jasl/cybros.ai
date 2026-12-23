# Nexus OAuth 设备码流程（v1）

本页定义连接器客户端（connector client）与运维终端客户端的完整协议契约：设备授权流程（RFC 8628）、刷新令牌轮换（RFC 6749 §6、RFC 9700）与令牌吊销（RFC 7009）。另一套独立的[应用登录客户端](application-login.md)在此基础上增加了人类登录态、带 PKCE 的授权码流程及自动配对连接能力（rho 默认使用该客户端）；本页所述的连接器客户端不支持授权码模式与浏览器重定向回调。

本协议用于将 Agent、Runner 或工具提供方（tool provider）连接到 Nexus。如需了解交互式 rho 安装引导，请参阅[安装默认套件](../../get-started/install.md)。注意本协议独立于模型供应商的[订阅 OAuth 授权](../platform-api/provider-authorization.md)：后者用于向 Nexus 安装上游模型供应商凭据，而不会将 Agent 接入 Nexus。

## 客户端身份 {#client-identity}

连接器设备授权仪式使用固定的第一方公开客户端标识符：

```
client_id = cybros-first-party-connector
```

该值仅作为 OAuth 协议元数据，而非业务实体。所有连接器机器请求都必须精确携带此字符串，否则一律返回 `invalid_client`。公开客户端不设 `client_secret`。

## 人类终端登录 {#human-terminal-login}

人类运维终端也可通过同一套设备授权仪式获取专属的 Platform API Session。向 `POST /oauth/device_authorization` 仅发送 `client_id=cybros-terminal`，将返回的 `verification_uri_complete` 与 `user_code` 展示给运维人员。浏览器端要求已登录的人类用户比对验证码并批准该终端；若浏览器已有有效登录会话（包括强制企业 SSO 的部署环境），可直接一键批准。若目标实例尚未完成首次初始化，起点接口返回 `409 initialization_required` 与公开初始化引导地址。

随后使用同一 `client_id`、返回的 `device_code` 与 `grant_type=urn:ietf:params:oauth:grant-type:device_code` 轮询 `POST /oauth/token`，同样适用下文定义的待决、降速（slow-down）、过期、取消与单次兑换规则。轮询成功返回：

```json
{
  "access_token": "…",
  "token_type": "Bearer",
  "expires_in": 2592000,
  "session": { "public_id": "01900000-0000-7000-8000-000000000010", "kind": "api", "expires_at": "2026-08-29T00:00:00Z" }
}
```

返回的 Bearer 令牌用于调用 Platform API，固定有效期 30 天。可通过携带该 Bearer 调用 `DELETE /api/v1/session` 或在浏览器 **Settings → Sessions** 页面将其吊销。终端登录不接受任何 Agent 或 Runner 声明、不签发刷新令牌，也不会连接任何执行器运行时。具体运维命令详见 [cmctl 运维命令行](../../operate/cmctl.md)。

## 请求、响应与缓存规范 {#requests-responses-and-caching}

- 机器端点仅接受 `application/x-www-form-urlencoded` 或 `application/json` 编码的 `POST` 请求（官方 SDK 线上传输固定使用 JSON，并由契约夹具锁定）；任何其他媒体类型一律返回 `invalid_request`，因为下方的重复标量检测器只解析这两种受控格式。表单或 JSON 中出现重复标量键同样返回 `invalid_request`。所有正常的端点成功响应与已定义的 OAuth 错误在非空正文时均为 JSON。
- 所有正常成功响应与已定义 OAuth 错误响应均强制携带 `Cache-Control: no-store` 与 `Pragma: no-cache`（遵循 RFC 6749 §5.1；设备授权起点响应因含敏感设备码同样固定携带这两个头）。
- 未捕获的应用内部异常或上游反向代理故障不属于 OAuth 响应契约：任何 `5xx` 响应体都可能是 JSON、非 JSON 或空正文，其媒体类型与缓存头不做稳定性承诺；客户端应根据 HTTP 状态码识别故障并兼容所有正文形态。
- 机器端点绝不使用 Cookie 或 CSRF 状态；反过来，浏览器端批准仪式也绝不接受 Bearer 令牌。
- 每个端点仅读取文档列出的参数字段。未知参数会被忽略（唯一的例外是已废弃的 `assignment_agent_public_id` 会被显式拒绝），空字符串视同未传；已声明的标量字段若重复出现，或传入了数组/对象，一律返回 `invalid_request`。
- 原始 `device_code`、访问令牌与刷新令牌明文**仅在签发它的那一次响应中出现一次**，绝不会在其他接口回显、绝不拼入任何 URL（完整验证链接 `verification_uri_complete` 仅携带公开的 `user_code`），且在服务端日志中全程脱敏；客户端实现同样必须在自身日志与诊断输出中将它们彻底脱敏。

## 凭据格式 {#credential-formats}

线上传输令牌对客户端而言是不透明字符串，仅前缀保持稳定：

| 凭据类型 | 格式形态 |
| --- | --- |
| Access token | `sk-cybros-api-v1-…`，签发后 1209600 秒（14 天）过期 |
| Refresh token | `rt-cybros-api-v1-…` |
| Device code | `dc-cybros-v1-…`，仅限单次连接事务使用 |
| User code | 取自字符集 `BCDFGHJKLMNPQRSTVWXZ` 的 8 位字符，展示格式为 `XXXX-XXXX` |

访问令牌一旦到达或超过过期时刻，在任何平面上均立即失效；认证请求绝不会顺延过期截止时间，其最近使用时间戳仅作接触采样记录。

## POST /oauth/device_authorization {#post-oauth-device-authorization}

开启一次设备连接事务。

请求体必须在以下两个完全互斥的连接形态中择一声明：分支 A（Agent 三元组）或分支 B（机器二元组/三元组）。将任一分支字段与另一分支的任意字段混传会直接返回 `invalid_request`。两个分支共用相同的浏览器审批仪式、轮询协议与错误词表。完整应用在连接成功后通过既有执行器宣告接口（announcement）挂载内置本地 Runner 能力，而不会注册第二台独立机器或获取另一条刷新凭据链。

所有请求必填的公共字段：

| 字段 | 规则 |
| --- | --- |
| `client_id` | 必须精确等于 `cybros-first-party-connector` |

为兼容通用第三方 OAuth 客户端库，接口接受并忽略可选标量参数 `scope`。Nexus 在此不进行任何 OAuth 权限范围协商——凭据权限完全由服务端签发时冻结的平面决定，响应中也绝不包含 `scope` 字段。

### 分支 A：Agent 连接 {#branch-a-agent-connection}

物化创建或重新连接当前授权人类名下的 Agent，并开启其持久连接（即记录该已登录应用实例的刷新令牌链）。该连接始终绑定该 Profile 唯一的 `agent` 投递地址：签发响应固定包含一枚成员平面凭据加上该地址的执行器传输平面凭据。

| 字段 | 规则 |
| --- | --- |
| `agent_identifier`（必填） | 程序实例的稳定非机密标识符，由产品固定常量与本地持久化的实例标识拼接而成：1–128 个可打印非 NUL 字符，首尾无空白字符，区分大小写精确匹配 |
| `agent_display_name`（必填） | 非空白字符串，最长 100 个字符；浏览器批准后由获胜的 Consume 写入由程序拥有的 Agent User 显示名 |
| `executor_display_name`（必填） | 非空白字符串，最长 100 个字符 |

### 分支 B：机器连接 {#branch-b-machine-connection}

仅物化创建或重新配对一个机器投递地址——`runner` 或 `tool_provider`（两者采用相同的注册结构，按名称提供工具服务并从任务池认领工作）。该分支不创建任何 Agent 成员，且仅返回一枚执行器传输平面凭据——机器只是投递地址，不是业务成员主体。

| 字段 | 规则 |
| --- | --- |
| `registration_identifier`（必填） | 机器程序实例的稳定非机密标识符，由产品固定常量与本地持久化的实例标识拼接而成；非空白，最长 128 个字符，区分大小写精确匹配 |
| `runner_display_name`（必填） | 非空白字符串，最长 100 个字符 |
| `executor_kind`（可选） | 缺省时默认为 `runner`，也可设为 `tool_provider`；任何其他值均返回 `invalid_request`。官方 SDK 始终显式发送该字段。 |

机器分支请求绝不能携带 `agent_identifier`、`agent_display_name` 或 `executor_display_name`：标识符分支本身即为请求形态判别器，`executor_kind` 专属于分支 B——Nexus 对分支 A 自动固定推导为 `agent`，在分支 A 中传入任何值的 `executor_kind` 一律返回 `invalid_request`。所请求的机器类型在创建授权记录时冻结为 `requested_executor_kind`，并在最终 Consume 兑现时按该类型签发。`assignment_scope` 不属于机器侧请求 Schema，也不由 SDK 发送；任何额外透传的同名参数均作为未知字段被忽略，绝无法影响授权作用域。独立机器的分配作用域由人类用户在浏览器端点击 Connect 时选择，且仅在 Consume 创建全新逻辑注册时生效。已废弃的 `assignment_agent_public_id` 选择器会被显式拒绝并返回 `invalid_request`，绝不会被静默忽略而意外创建出权限更宽的机器。

#### 实例标识符 {#the-instance-identifier}

Agent 与 Runner 程序在首次初始化本地主目录（home）时，会将跨版本稳定的产品常量与持久化在本地的随机实例后缀组合成完整标识符——例如 rho 发送 `rho.<instance_id>`，独立 runner 发送 `rho-env.<instance_id>`。Nexus 将完整字符串视为不透明键，不解析其中任何一段；浏览器审批页也绝不展示该内部标识或要求用户手动填写。在同一主目录下重启进程会保持相同的逻辑身份；新建一个全新主目录则会产生另一个独立实例。使用完全相同的标识符重新完成连接会就地重新配对原地址并围栏废止旧凭据。严禁通过手工复制凭据文件到多个目录来运行多个并发进程实例。

#### Agent 唯一键 {#the-agent-key}

Nexus 使用精确的 `(account_id, agent_identifier)` 唯一键。若某个标识已被另一位人类负责人绑定名下，连接会被直接拒绝（包含通过本保留连接器发起的流程）。底层数据库唯一索引不带状态过滤谓词，因此无论活跃还是已移除的记录都会占住该槽位，绝不会出现同一标识对应多个候选 Profile 的歧义：若命中活跃行则直接重连；若命中已移除行则自动恢复并重连；仅当键完全不存在时，才在该人类名下新建一个 Agent User。模型层校验提供友好的唯一性报错，并发竞态则由数据库唯一约束兜底裁决。`status=suspended` 的 Agent 违反领域模型与受支持生命周期不变量，线上传输契约不为绕过应用层直接篡改出的此类非法行定义兼容映射。

#### Runner 唯一键与分配作用域 {#the-runner-key-and-its-scope}

对于发起批准的人类管理者（manager），相同的完整 Runner 实例标识符无论分配作用域如何，都唯一解析到同一个 `(account_id, manager_id, registration_identifier)` 逻辑注册键：全新主目录注册为新实例，同一主目录重连则命中原键。浏览器 Connect 页面仅在创建全新逻辑注册时提供 `user_private | account_wide` 选择；若命中现存未吊销的活跃注册，重新配对会原样保留已存储的作用域。只有在旧注册被终态吊销（revoked）后，后续使用同一键发起的新注册才能重新选择作用域。

#### 显示名称 {#names}

每次获胜的 Consume 都会将最新的 `agent_display_name` 写入映射的 Agent User。配对型 Agent 统一通过此设备连接动态创建，不存在管理员后台预先手工创建的路径；浏览器与管理员界面均不允许编辑由程序自身拥有的 Agent 名称，且浏览器连接确认页不展示 `agent_display_name`。`executor_display_name` 用于命名该 Profile 当前的投递地址，重新配对时会同步更新该名称——因为地址显示名归程序所有，由当前最新连上的程序实例决定其名称。

#### 不协商 OAuth scope {#scope-is-not-negotiated}

本协议不存在协商式 OAuth `scope` 授权：在封闭的第一方连接流程中无需协商任何权限子集，凭据的全部权限边界即为其签发时冻结的平面。Nexus 之所以接受并忽略可选的标量 `scope` 参数，仅仅是为了让标准现成 OAuth 客户端库无需特殊改写请求体；传空或非空标量均不产生任何授权效果，既不入库也不回显。`admin` 管理权限在此处从结构上不可达（Agent User 角色永久固定为 `member`，且本客户端从不签发人类 `platform` 凭据）。名称或标识符缺失/非法，或分支 A 未传 `executor_display_name`，均直接返回 `invalid_request`。独立机器的 `assignment_scope` 是浏览器端批准新机器注册时的业务 ACL 属性，绝非协商式 OAuth `scope`。

#### 各分支物化结果 {#what-each-branch-materializes}

连接形态完全由请求参数分支决定：Agent 请求始终物化或重新配对目标 Profile 的唯一 `agent` 地址（以必填的 `executor_display_name` 命名）；机器请求则物化或重新配对所请求类型的机器地址（默认 `runner`，按需指定 `tool_provider`）。机器类型仅由分支 B 请求参数指定，浏览器审批页只展示对应标题（“Connect runner”或“Connect tools provider”）而不提供类型下拉切换，最终在轮询兑换成功那一刻原子落库：

- **Agent 分支** → 获胜的那次轮询开启该 Profile 的**连接（刷新链）**及其唯一的逻辑投递地址（命名为 `executor_display_name`）。每个 Agent 最多只拥有一个当前逻辑地址，因此再次完成连接会**就地重新配对同一地址**：`public_id` 保持不变，`credential_epoch` 递增，前一次连接持有的所有凭据立即全部失效——传输凭据因代数围栏失效，成员凭据因旧刷新链被新链取代并一并吊销而失效。多入口接入的应用程序应在自身架构侧多路复用同一连接，而不会在 Nexus 上为同一 Profile 创建多个地址。当管理员移除该 Agent User 时，系统会同步围栏切断其成员凭据并推进该地址的 `credential_epoch`（地址记录本身与 `public_id` 保持活跃），旧凭据立即返回 `401`，关联工作在后台异步强停；独立注册的 Runner 不受影响。常规恢复操作不会复活旧凭据或阻塞等待后台清理；重新发起一次成功连接即可按需恢复同一 Profile 并用全新凭据重新配对原地址。挂载在该应用地址上的内置 Runner 服务共享完全一致的代数与移除生命周期。

**分支 B（机器连接）**解析精确的 `(account_id, manager_id, registration_identifier)` 键——该键跨 `runner` 与 `tool_provider` 两种机器类型保持类型无关唯一（数据库在未吊销行上建有部分唯一索引作为硬边界）。命中活跃行时会**就地重新配对该机器**：投递地址、`public_id`、机器类型、人类管理者与已存分配作用域全部保留，`credential_epoch` 递增并围栏废止旧设备凭据。若现存活跃行的机器类型与本次授权请求声明的类型不一致，系统将其视为非法漂移予以拒绝：授权记录立即作废，轮询返回 `access_denied`（机器类型与作用域一样在首次创建时冻结）。若不存在活跃匹配行，则在当前连接人类名下创建所请求类型的新机器，并写入本次连接冻结的分配作用域。运行中的独立 Runner 通过 OAuth 协议自行轮换凭据，而唯有其人类管理者本人拥有 `/runners` 下的管理与吊销权限；凭据失效后，Runner 使用原 `registration_identifier` 重新连接即可保持原有公开身份不变。`account_wide` 纯粹是针对新任务的派发准入 ACL，不会向其他管理员授予查看、获取凭据、吊销、接管或紧急下线他人名下 Runner 的任何权限。v1 不提供修改作用域或转移机器管理者的命令。

“单一当前注册”是逻辑凭据层面的约束而非物理机器指纹锁：Bearer 令牌仅证明持有当前有效密钥，Nexus 无法区分偷偷拷贝了同一份密钥文件并发运行的两个操作系统进程——此类手工复制并发属于不受支持的违规用法，不会变成两台可分别管理的独立设备。客户端 IP 与 `User-Agent` 仅作审计线索，绝不作为注册键或唯一性判据。

浏览器端点击 Connect 时，Nexus 会冻结目标主地址当时的内部配对基线状态——若存在唯一活跃匹配地址，冻结其身份/代数/生命周期；否则若存在保留期内的最新终态吊销标记，冻结该终态标记；否则记录为“不存在”。冻结了终态标记的已批准（Connected）授权在落定前会阻止后台清理器回收该标记行；待所有持久依赖结束后该标记可被正常回收，此后的新 Connect 即可合法观察到“不存在”。如果多笔待决授权先后针对同一基线状态完成了浏览器 Connect，**只有第一个成功执行 Consume 轮询兑换的请求**能够创建或重新配对地址并签发凭据，其余竞争者一律以 `access_denied` 告终。在该次成功后新发起并完成 Connect 的下一笔授权则会看到更新后的状态，从而可以有意执行下一次重新配对；而更早之前创建的旧授权绝不会自动刷新其冻结的前置条件，因此永远无法倒退覆盖更新的配对结果，也无法撤销期间发生的显式吊销。

起点成功响应（`200`）：

```json
{
  "device_code": "dc-cybros-v1-…",
  "user_code": "BCDF-GHJK",
  "verification_uri": "https://nexus.example/oauth/device",
  "verification_uri_complete": "https://nexus.example/oauth/device?user_code=BCDF-GHJK",
  "expires_in": 900,
  "interval": 5
}
```

验证地址均为绝对 URL：直连 `localhost` 或局域网 IP 部署时使用发起该授权请求的实际访问源；当部署显式配置了规范 `BASE_URL` 域名时，则统一使用该规范源覆盖请求头中的 Host/协议/端口。`verification_uri_complete` 仅用于自动预填公开验证码。浏览器批准要求处于活跃状态的已登录人类核对屏幕上显示的验证码：Agent 连接始终绑定当前人类自己的负责人键；机器连接（页面标题明确区分 Runner 或 Tools provider）始终将当前人类设为管理者。普通成员注册全新独立机器时固定为 `user_private`；所有者或管理员连接自己的全新独立 Runner 时会额外看到一个默认未勾选的 **account-wide** 复选框，勾选后为该新注册启用 `account_wide`（管理员角色仅允许在自己名下新注册时做此初始 ACL 选择，不会改变管理者归属键，也无权管理他人 Runner；已有活跃注册重新配对时直接沿用原作用域）。

客户端程序必须清晰展示格式化后的 `user_code`，并提示用户在 Nexus 连接确认页上核对该验证码是否一致。从创建授权到完成浏览器批准与最终轮询取回令牌的整个事务必须在 `expires_in`（900 秒）内全部完成；点击浏览器 Connect 不会延长该截止时间。无论是浏览器批准还是令牌签发，服务端都会在获取所需的成员与执行器行锁之后、正式落库写入之前再次复核原始截止时间——一旦截止时刻已过，即便 HTTP 请求在超时前到达也会被拒绝。

## POST /oauth/device_authorization/cancellation {#post-oauth-device-authorization-cancellation}

这是 Cybros 提供的第一方机器扩展端点（并非 RFC 8628 标准端点），用于在客户端程序主动放弃等待时，安全取消自己仍持有原始 `device_code` 明文的那笔短生命周期设备授权。

请求字段：`client_id`、`device_code`，以及上文所述仅作兼容忽略的可选标量 `scope`。未知字段忽略，已声明字段重复或非标量按通用规则返回 `invalid_request`。格式错误、未知或客户端不匹配的 `device_code` 返回 `invalid_grant`——收到该错误绝不代表可以安全停止轮询。任何响应中都绝不会回显 `device_code`。

取消（Cancel）与兑换（Consume）在同一行 `DeviceAuthorization` 记录上加锁串行化：

| 响应结果 | 规范含义 |
| --- | --- |
| `200`（空响应体） | 取消成功获胜，或该授权原本已处于 `canceled`、`expired` 或 `invalidated` 安全终态；未产生任何凭据副作用，客户端可立即安全停止轮询器 |
| `409 {"error":"too_late"}` | Consume 已经抢先一步提交成功；客户端**绝不能强杀轮询器**，必须等待在途的令牌响应正常返回并采纳落盘 |

当取消在 `pending` 或 `connected` 状态下获胜时，Nexus 在单事务内原子地将该授权标记为 `canceled` 并清空其冻结的浏览器映射/配对元组，不会创建或修改任何 Agent、Executor、访问令牌、刷新令牌或刷新族；后续若再发起令牌轮询将收到 `access_denied`。对已处于安全终态的授权重复调用取消幂等返回 `200`。

凡收到 `invalid_client`、`invalid_request`、`invalid_grant`、`429` 限流、网络传输异常或任何 `5xx`，均属于**非安全未知结果**：调用方必须保留当前仪式上下文，绝不能擅自推定可以安全放弃——这一刻意的不对称设计消除了“服务端 Consume 已提交落库但成功响应尚在网络传输途中”的丢凭据竞态窗口。

## POST /oauth/token {#post-oauth-token}

单一端点承载两种授权类型（`grant_type`）：缺失 `grant_type` 或缺失对应授权类型的密钥参数返回 `invalid_request`；未知的 `grant_type` 返回 `unsupported_grant_type`。客户端身份校验先于密钥查找执行；传入了格式错误、未知或不匹配的密钥统一返回 `invalid_grant`，不区分具体哪一项校验未通过。

### grant_type=urn:ietf:params:oauth:grant-type:device_code {#grant-type-urn-ietf-params-oauth-grant-type-device-code}

请求字段：`client_id`、`device_code`，以及可选兼容标量 `scope`（忽略且绝不出现在响应中）。

每个客户端实例按最新获知的 `interval` 间隔轮询。对于常规串行过快轮询，Nexus 以尽力而为方式返回 `slow_down` 防滥用提示，每次将持久化的轮询间隔上调 5 秒（封顶 60 秒）。若多个并发客户端实例共享同一笔授权，可能同时观察到 `authorization_pending` 或合并一次间隔递增；系统提供的硬性一致性保证是：同一笔授权最多只能有一次 Consume 成功签发凭据，且针对同一冻结配对基线的多笔已批准授权最多只能有一笔赢得状态跃迁。事务未决或终结期间的错误码定义如下：

| `error` | 含义与处置要求 |
| --- | --- |
| `authorization_pending` | 等待浏览器端批准；保持当前间隔继续轮询 |
| `slow_down` | 轮询过快，服务端已调大间隔——退避拉长下次等待时间 |
| `expired_token` | 900 秒事务总截止时间已过；立即终止本次授权流程 |
| `access_denied` | 用户取消，或已批准的授权在兑现前因权限变更/配对基线漂移而作废；立即终止本次授权流程 |
| `invalid_grant` | 未知、格式非法或已被消费兑现过的 `device_code` |

遇到任一终态失败后，若需重新发起设备授权，必须由应用程序交互或运维人员显式触发——**严禁客户端自动静默重启浏览器设备码流程**。

已被成功消费的 `device_code` 即使在超过 900 秒截止期后重放，依然返回 `invalid_grant`。成功兑换会在单事务内原子签发该连接的完整凭据包、刷新令牌族并落地执行器配对变更：无论分支 A 还是分支 B，命中未吊销的活跃地址都会就地重新配对并递增 `credential_epoch` 以围栏废止旧连接凭据；从未连接过或已被终态吊销的键则会创建全新的 Executor 记录与 `public_id`（已吊销历史绝不复活；分支 A 同步吊销旧刷新链的完整规则见上文）。

重新配对不会迁移旧代数（epoch）已经认领（claimed）的在途任务：新代数可以认领发往该执行器但尚未被认领的新任务，而已被旧代数认领的任务绝不会二次派发；被围栏拦截的旧代数也无法再继续提交结果。这些在途已认领任务会按其原有的截止时间与副作用属性（effect profile）自然收敛——可安全重放的任务转为 `timed_out`，不可重放的任务转为 `uncertain`；而在围栏前已经成功提交（committed）的结果依然有效并正常继续物化。恢复规则详见[执行器替换与在途工作处理](../agent-api/executor.md#replacement-and-work-in-flight)。

### grant_type=refresh_token {#grant-type-refresh-token}

请求字段：`client_id`、`refresh_token`，以及可选兼容标量 `scope`（忽略且绝不回显）。刷新轮换始终原样重签该连接对应的凭据包，不进行任何权限重协商。

只有该刷新族当前最新签发的那枚刷新令牌可以成功轮换：轮换成功后立即将其标记为已被取代（superseded），并返回全新的访问令牌 + 刷新令牌组合。

刷新令牌族仅在长期闲置不用时才会按滚动不活跃窗口自然失效（每次成功轮换都会重置该窗口）。该闲置窗口固定等于两倍访问令牌有效期（由常量直接派生而非随意拍定：必须长于该族签发的任何访问令牌寿命，防止子访问令牌尚在有效期内而父刷新族已被垃圾回收）。系统**刻意不设绝对日历寿命上限**：只要连接持续正常轮换，无论运行多久都一直保持有效——因为按固定日历强制过期一个正常工作的后台连接只会毫无安全收益地迫使人类重新走一遍浏览器审批；真正限制泄露影响面的是**单次轮换加旧令牌重用检测（reuse detection）**，而非倒计时。持当前最新令牌在超过闲置窗口后请求刷新属于正常闲置过期，仅返回 `invalid_grant` 而不触发其他动作；但在重放证据保留期内再次出示**已被消费取代过的历史旧刷新令牌**则构成令牌重用攻击——服务端会立即吊销整条刷新族及其签发的所有仍在有效期内的访问令牌，并同样返回不透露内部细节的 `invalid_grant`。当网络断连或未捕获/代理 `5xx` 导致客户端无法确认本次轮换是否已在服务端提交时，客户端必须将当前连接判定为终态丢失并向上抛出授权丢失错误，**严禁拿同一枚刷新令牌盲目重试，也严禁自动重启 DeviceFlow**（唯有底层传输层能确凿证明字节根本未发出时，才允许作为“请求未发送”安全重试原刷新令牌）。

### 成功响应结构（两种 grant_type 通用） {#success-shape-both-grants}

```json
{
  "access_token": "sk-cybros-api-v1-…",
  "plane": "member",
  "executor_access_token": "sk-cybros-api-v1-…",
  "refresh_token": "rt-cybros-api-v1-…",
  "token_type": "Bearer",
  "expires_in": 1209600
}
```

一条连接对应一条签发**凭据包（credential bundle）**的刷新链。`access_token` 承载包内的主凭据，`plane` 显式标明该主凭据所属的平面（`member` 或 `executor_transport`）。请勿根据最初发起的请求分支硬编码假定平面：Agent 连接正常情况下以 `member` 凭据领衔，但如果某条连接链的成员平面权限此后单独失效，刷新时便会退化为仅重签传输半边并以 `executor_transport` 领衔（与无身份的独立 Runner 响应形态完全一致）。`executor_access_token` 仅在凭据包同时包含双平面时伴随出现，且固定属于 `executor_transport` 平面；以传输平面领衔的响应绝不包含该附加字段。（注：管理员移除 Agent 不属于此类仅保留传输平面的降级——移除 Agent 会同时推进执行器代数围栏，因此旧刷新令牌会直接返回 `invalid_grant`，无法再签发任何平面。）每枚密钥严格只服务于单一平面：成员凭据在执行器传输端点上会被拒绝，反之亦然。刷新操作原子轮换整个凭据包并返回相同结构；吊销链上任意一枚凭据都会终止整条刷新链。本连接器流程中不存在嵌套的 `runner` 子对象——应用自身与内置 Runner 服务共用该应用唯一的传输凭据；响应中也从不包含 `scope` 字段（RFC 6749 §5.1 仅在发生作用域变更协商时要求回显，此处无任何协商），亦不返回任何额外字段。

## POST /oauth/revoke {#post-oauth-revoke}

请求字段：`client_id`、`token` 以及可选的非权威提示字段 `token_type_hint`。

缺少必填结构字段返回 `invalid_request`；缺失或错误的 `client_id` 返回 `invalid_client`。通过这两项基础校验后，响应始终返回空正文的 `200`——绝不向外透露该令牌原本是否存在、是否早已吊销或是否已自然过期（遵循 RFC 7009）。

传入受识别的刷新令牌会吊销其所属的整个刷新族以及该族签发的所有未过期访问令牌；传入受识别的 OAuth 访问令牌同样会同时吊销其自身及签发它的整个刷新族；传入受识别的独立静态访问令牌（Agent 成员静态密钥、执行器静态密钥或人类个人令牌）因无刷新族而仅精确吊销该单条记录。因此，吊销任意一枚 OAuth 凭据都会彻底斩断该连接的刷新链；客户端程序应报告终态授权丢失并等待显式的重新连接操作，绝不自动启动 DeviceFlow。

## 浏览器端批准仪式（人类侧） {#browser-ceremony-human-side}

`GET /oauth/device` 是设备客户端唯一引用的稳定浏览器入口地址。处于活跃状态的已登录人类输入（或通过预填链接带入）用户验证码，与设备端展示的验证码核对无误后，页面仅展示本次连接类型、剩余有效时间及必要状态，供用户点击 **Connect** 或 **Cancel**。确认页刻意不展示 `agent_identifier`、`registration_identifier`、程序上报的显示名称、底层执行器类型枚举、执行器名称、已有 Agent 列表或执行器拓扑，也不提供选择具体 Agent 或执行器的下拉框。对于独立 Runner 连接，普通成员固定采用个人 `user_private` 初始 ACL；所有者或管理员连接自己的独立 Runner 时，仅在当前无匹配活跃注册的情况下额外看到一个默认未勾选的全账户共享（account-wide）复选框；若命中已有活跃注册，则直接只读展示已存作用域并在重新配对时原样保留。应用连接不展示机器分配作用域控件。

所有 Agent 与 Runner 连接确认页始终固定渲染同一段条件式替换警告文案（该文案本身绝不断言目标逻辑地址当前是否在线或是否已连接）：

> If this Agent or runner is already connected, once the requesting device finishes connecting,
> the winning Consume replaces that connection and invalidates the previous device's credentials.
> Work that has not started may continue under the new epoch. Running work does not move
> to the new device and may fail or become uncertain.

即使后台此刻尚不存在该地址，这段提示也刻意保持条件句式，防止页面渲染瞬间的观测结果沦为过期的状态承诺。独立的 Runner ACL 区域会根据实时匹配情况展示固定既有作用域或新注册初始作用域复选框，同时在表单中回传 `GET` 渲染时观察到的活跃注册 `public_id`（无匹配时传显式 `absent` 标记）。该回传值仅作不可信的只读拒绝前置条件：`POST` 提交时服务端会加锁并按当前人类管理者键重新解析，一旦发现与渲染时不一致便保持授权挂起并提示刷新页面确认——前端回传值绝不能指定其他键、授予越权许可或篡改作用域。`POST` 成功后会将配对基线标记冻结写入 `DeviceAuthorization`，使得后续 Consume 同样能够拦截 Connect 之后发生的任何并发地址变更。

点击 **Connect** 按钮这一刻本身并不会立即替换线上连接：Connect 只是在授权记录上冻结获批后果；唯有请求设备随后成功完成获胜的那次 Consume 轮询，才会真正推进 `credential_epoch` 并围栏废止旧设备凭据。

Connect 会确定性地解析并冻结分支后果：重连、恢复或新建当前人类名下映射的 Agent User；或者重新配对当前人类的 Runner（无活跃匹配时按获准的初始分配作用域新建）。独立 Runner 分支将浏览器的选择记录在 `selected_assignment_scope` 中，机器侧请求无法篡改它；获胜的 Consume 在新建注册时写入该作用域，在重新配对时保留原作用域。点击 **Cancel** 不授予任何权限。由于全部业务实体变更（创建/恢复 Profile、写入程序显示名、派生执行器及签发所有凭据）都在设备侧唯一获胜的那次轮询事务内一并原子提交，如果一笔已点击 Connect 的授权最终未被设备轮询消费，数据库中留下的仅仅是一条短命的 `DeviceAuthorization` 请求记录，不会残留任何半成品成员、执行器或凭据，并会在原始截止时间到期及有界保留期结束后自动清扫回收。Web 控制台绝不展示任何签发出的密钥明文。

设备授权记录的状态机路径为：`pending → connected → consumed`、`pending → canceled|expired` 或 `connected → canceled|expired|invalidated`。处于已批准但尚未被轮询消费（`connected`）状态的授权依然支持随时取消——因为此时尚未创建任何需要回滚的目标权限实体。浏览器端取消与第一方机器取消接口共用同一状态转换；取消（`canceled`）与漂移作废（`invalidated`）在轮询客户端视角下统一映射为标准 RFC 错误码 `access_denied`。

设备仪式页面统一设置 `Cache-Control: no-store` 与 `Referrer-Policy: no-referrer`。验证码核验通过后会在当前浏览器中建立绑定的验证上下文；刷新页面或点击浏览器后退不会重置其曝光次数配额。若中途遇到登录 Session 过期、重新认证或用户主动切换登录账号，浏览器验证上下文仍会保留，但服务端会针对切换后的当前人类重新解析实例映射，且点击 Connect 或 Cancel 时该人类必须处于活跃状态。登录拦截页与强制改密拦截页按标签页独立携带安全的同源 `GET` 回跳地址；被拦截中断的 `POST` 绝不会自动重放，通过验证门禁后浏览器会安全回到确认页 `GET` 供用户显式再次点击。

携带回跳目标的登录页与修改密码页同样设置 `Cache-Control: no-store`，并保持全站默认的 `Referrer-Policy: same-origin`：既保证同源原生表单提交携带 CSRF 校验所需的 `Origin`，又确保跨源跳转不泄露 `Referer`。

单个用户验证码的曝光预算最多允许 5 个不同的成功浏览器验证上下文；超出预算后该验证码即停止通过核验。猜错验证码受独立限流保护，且错误提示绝不透露某串验证码是否存在。浏览器端全程仅携带**唯一一枚**加密的 `HttpOnly` 上下文 Cookie（绝不为每笔授权分别种 Cookie）；Nexus 在每笔授权下最多挂载 5 条子验证行并仅存储上下文摘要，这些子行无独立生命周期，随父授权记录一并级联删除。当浏览器首次访问尚未携带该上下文 Cookie 时，Nexus 使用专用服务端 HMAC 密钥从当前已解析的浏览器 Session 确定性派生初始值——因此同一登录会话下的并发首请求自然收敛到同一上下文，且不会暴露 Session `public_id` 或任何会话凭据；一旦种下该上下文 Cookie，后续即以它为准，独立于日后的登录 Session 轮换，在仪式进行期间自动续期，并在授权 TTL 加终态保留窗口后自然过期。这一设计既严格控制了请求头体积，又支持多标签页并行审批且跨登录态更换不丢失上下文。

## 错误码、状态码与速率限制 {#errors-statuses-and-rate-limits}

所有已定义的 OAuth 机器端点错误均采用 RFC 顶层扁平封装——`{"error": "…"}`（仅含单一英文错误码字符串，无嵌套 `error` 对象，线上报文不包含本地化说明文本）。

| 结果场景 | HTTP 状态码 |
| --- | --- |
| 成功（创建设备授权、签发/刷新令牌、受理吊销） | 200 |
| `invalid_request`, `invalid_client`, `invalid_grant`, `unsupported_grant_type`, `authorization_pending`, `slow_down`, `expired_token`, `access_denied` | 400 |
| 第一方机器取消竞态落败于 Consume — `too_late` | 409 |
| 传输层速率限制 — `temporarily_unavailable` | 429 + `Retry-After`（整秒数） |

请严格区分传输层限流（HTTP `429`）与协议内轮询节流（HTTP `400` 下的 `authorization_pending` / `slow_down`）：遇到 `429` 时须严格按 `Retry-After` 秒数等待后再恢复原协议流程。`invalid_client` 固定返回 `400`（v1 在请求体中验证公开客户端 ID，绝不使用 `Authorization` 请求头认证客户端）。

创建设备授权接口限制每个源 IP 每分钟最多 6 次请求，耗尽时返回 `Retry-After: 60`。机器端取消接口与令牌吊销接口各自独立限制每个源 IP 每分钟最多 12 次请求，耗尽时返回 `Retry-After: 5`；触发取消限流并不代表该笔授权已被成功取消。

`POST /oauth/token` 首先执行两层固定 1 分钟传输限流：每个请求先扣减每分钟 12,000 次的源 IP 兜底上限；当客户端合法且密钥可解析识别时，每分钟 120 次的常规配额按 `DeviceAuthorization`（设备码轮询）或 `RefreshTokenFamily`（刷新轮换）独立计费；无法解析命中的标量密钥则回退按源 IP 扣减常规配额，防止随机伪造值撑爆缓存键。原始密钥明文与摘要绝不进入限流键。同一 NAT 后的不同有效授权/刷新族各自享有独立的常规配额，IP 地址绝不充当凭据、设备或注册身份。耗尽任一分钟级计数器均返回 `temporarily_unavailable` 与 `Retry-After: 60`。

已识别的刷新令牌请求还会额外扣减持久化写入配额：每个刷新族每小时最多 12 次请求，以及整个单例 Account 全局每小时最多 120 次请求。只要刷新密钥解析命中（包括因重放或状态不符而被拒的请求）均计入该配额，确保在受支持的入口流量上限下，成功轮换产生的历史证据绝不会超出有界后台清理器的回收能力。该小时级写入限额不适用于设备码轮询与未知密钥，因此不会把共享 NAT 地址变成凭据身份锁。耗尽任一小时级配额均返回 `temporarily_unavailable` 与 `Retry-After: 3600`。

未捕获的应用异常与反向代理 `5xx` 属于传输故障而非已定义 OAuth 错误；客户端不得强求 `5xx` 响应符合 OAuth JSON 封装、特定媒体类型或特定缓存响应头。

## 客户端实现要求 {#client-implementation-requirements}

- 单个 DeviceFlow 客户端实例的轮询间隔绝不得短于最近一次观测到的服务端 `interval`；收到 `slow_down` 与 `Retry-After` 只能单调拉长下一次等待延迟（这是单实例协作节流，而非跨进程锁）。轮询过程须对连续传输故障维护独立的有限重试预算，未捕获的 `5xx` 与网络连接失败一样消耗该连续故障预算；一旦收到任何受控响应（成功凭据、已定义 OAuth 错误或 `429` 限流）即重置连续故障计数，预算耗尽则向上报告失败。具体重试次数与退避公式不作硬性锁定，但任何重试或退避都绝不得超过 900 秒授权总截止时间。
- 在准备本地主目录时生成跨重启持久保存的实例后缀，与跨版本稳定的产品常量拼接为完整的 `agent_identifier` 或 `registration_identifier` 发送，绝不让人类用户手动输入或选择该标识。每个新主目录对应独立实例；重连时复用原主目录已保存的标识符发起全新设备码流程，严禁跨独立目录拷贝共享凭据文件。
- 严格按“仅展示一次”纪律安全存储收到的凭据，并在所有日志、异常堆栈与诊断输出中脱敏全部 `sk-`、`rt-` 与 `dc-` 前缀值。
- 将 `access_denied`、`expired_token` 以及刷新令牌重用/闲置过期一律视作当前连接的终态失效：清晰报告授权丢失，并要求应用交互或运维人员显式触发下一次设备授权，**绝不自动静默重启 DeviceFlow**。
- 将结果不确定的刷新轮换（如请求发出后断连或收到 `5xx`）一律视作终态连接丢失，**绝不重发同一枚刷新令牌**；唯有底层传输层能够确凿证明请求字节尚未发出时，方可安全重试原刷新令牌。
