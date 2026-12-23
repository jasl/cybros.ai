# Platform API v1

状态：已实现的 Platform API 各资源的现行生效契约。

Platform API 是挂载在 `/api/v1` 下的 JSON 接口面，服务于人类成员的个人设置与全账户系统管理。其中 `/api/v1/admin` 下的系统设置仅对当前处于活跃状态的人类所有者（owner）或管理员（admin）可见可用；个人设置端点则不要求管理员角色。下方各资源参考页详细定义了每个端点族的请求格式、响应结构、权限规则与生命周期行为。

在浏览器界面中，本 API 家族专门支撑各类设置页面。对话及其他智能体业务工作一律走成员平面的 [Agent API](agent-api.md)；Nexus 浏览器工作台则使用其自带 CSRF 保护的 HTML 路由。`cmctl` 是消费 Platform API 设置能力的命令行客户端。无论通过哪种入口发起请求，调用方都必须出示目标资源所要求的凭据与角色权限——仅仅打开某个设置页面本身不会授予任何 API 权限。

## 请求规范 {#requests}

文档示例统一发送 `Authorization: Bearer <credential>` 与 `Accept: application/json`；携带 JSON 请求体的请求同时发送 `Content-Type: application/json`。Platform API 家族同样遵循 Rails HTTP Token 语法，兼容 `Token` 方案前缀，推荐使用 `Bearer`。

所有资源 `public_id` 字段及路由中的成员 ID 均为 UUIDv7 字符串。供应商 ID 与模型引用采用目录规范名，例如 `openrouter` 与 `openrouter/provider/model`。以 `*_at` 结尾的字段均为 ISO8601 UTC 时间戳。

## 身份认证 {#authentication}

现行 Platform API 接受以下三类凭据：

- 以 `sk-cybros-session-v1-` 开头的 `api` 类型 Session Bearer 令牌。
- 以 `sk-cybros-api-v1-` 开头的成员访问令牌——但仅限签发时冻结的凭据平面为 `platform` 且所属成员当前为活跃人类用户。应用 OAuth 登录令牌与人类个人令牌均使用该平面；访问 `/api/v1/admin` 还额外要求该人类当前具备 `owner` 或 `admin` 角色。
- 同源浏览器 Session Cookie——**仅限安全的 `GET` 与 `HEAD` 读取请求**。由于本 JSON 接口家族不走表单 CSRF 令牌保护，浏览器 Cookie 绝不能授权任何 Platform API 写操作（mutation）。如果浏览器 Session 关联的登录身份（Identity）仍处于强制待修改密码状态，请求会直接返回 `401`；Platform JSON 接口绝不会返回跳转到 Web 修改密码页的重定向。

应用 OAuth 登录详见[应用登录（Application login）](oauth/application-login.md)。`member` 平面的访问令牌专属于 `/agent_api/v1`，在本 API 家族中一律无效。凭据平面在签发那一刻即固定为单一值，因此不存在能同时横跨两个 API 家族的令牌，后续成员角色变更也绝不会改变既有令牌的所属平面。

每次请求都会实时重新评估认证状态。已过期、已吊销、被权限代数围栏（authority-fenced）拦截、处于安全恢复围栏（recovery-fenced）、跨家族误用或其他不可用凭据统一返回 `401 Unauthorized`。只要请求携带了 `Authorization` 请求头，服务端就将其视为唯一权威认证尝试：一旦校验失败立即返回 `401`，绝不会静默回退去读取浏览器 Cookie；只有在完全未携带 `Authorization` 请求头时，安全读取请求才会检查浏览器 Cookie。

受保护资源的认证失败响应统一附带 `WWW-Authenticate: Bearer realm="Nexus"` 与 JSON 错误码 `unauthorized`。创建 Session 端点自身的凭据与策略错误码详见[登录会话（Session）](platform-api/session.md)。

## 错误响应 {#errors}

由控制器处理的错误统一使用单层 JSON 封装：

```json
{
  "error": {
    "code": "unauthorized",
    "message": "Unauthorized"
  }
}
```

格式非法的 JSON 请求体返回 `400 bad_request` JSON 封装。格式非法的 URL 查询字符串会在进入控制器分发前由 Rails 直接拦截并返回 `400`，其响应体与媒体类型不属于稳定的 Platform API 契约。各端点可在自身文档中声明额外的稳定业务错误码。传输层触发限流时返回 HTTP `429`、错误码 `rate_limited` 以及值为整秒数的 `Retry-After` 响应头。

未捕获的应用异常与反向代理故障可能返回 JSON、非 JSON 或空正文的 `5xx` 响应；客户端必须兼容这三种表现形态并依据 HTTP 状态码识别故障。网络断连或收到 `5xx` 并不证明写操作一定未被提交：在重试变更请求前，请遵循目标资源文档说明的回读确认或幂等键重放规则。

## 读取语义 {#read-semantics}

Platform API 的 `GET` 资源动作均为纯观测性质且开销有界。成员访问令牌认证成功后，最多每小时抽样刷新一次非权威的 `last_used_at` 时间戳；资源读取动作本身绝不会延长或轮换凭据、发起外部网络 I/O、自动修复业务状态或触发后台任务。读取 Session 资源绝不会延长其固定的绝对过期时间。

系统升级与部署管理（Deployment administration）是一个受控的本机 IPC 例外：其读取接口通过私有 Unix 域套接字观察独立安装管理守护进程的持久化状态，但不会联网查询镜像仓库、不会调用 Docker 命令，也不会推进升级流程。

## 资源目录 {#resources}

- [Session](platform-api/session.md) — 创建、查看与吊销当前出示的 API Session。
- [Profile](platform-api/profile.md) — 查看当前行动成员身份及所出示凭据的权限平面。
- [Persona](platform-api/persona.md) — 管理已认证人类成员的持久化个人画像提示词文档。
- [Agent settings](platform-api/agents.md) 与 [Agent API keys](platform-api/agent-api-keys.md) — 提供归属人类负责人的 Agent 连接与静态密钥管理。
- [Managed Runners](platform-api/runners.md) — 管理独立 Runner 与工具提供方的机器声明、分配作用域与执行准入状态。
- [Admin Users](platform-api/admin-users.md) — 由管理员授权执行的人类/Agent 成员移除操作。
- [Admin Deployment](platform-api/admin-deployment.md) — 查看可用 Nexus 版本与已受理的 Nexus 升级任务状态。
- [Admin Models](platform-api/admin-models.md) — 管理供应商与模型定义、模型可用性与可见性、供应商启用状态、只写 API 密钥及一次性账户计费单位设置。
- [Account Retention](platform-api/retention.md) — 配置在保留会话文本前提下的已完成执行明细自动清理窗口。
- [Admin Model Usage](platform-api/admin-model-usage.md) — 查询全账户记录的模型用量与成本汇总统计。
- [Provider subscription authorization](platform-api/provider-authorization.md) — 由人类管理员发起、查看、恢复、显式重启或清除模型供应商订阅 OAuth 授权会话。
