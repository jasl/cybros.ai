# Nexus 部署与升级管理

部署管理资源要求当前操作者为活跃的人类 `owner` 或管理员。适用 [Platform 认证规则](../platform-api.md#authentication)：写操作必须出示 Bearer 凭据，同源浏览器 Session Cookie 仅可授权安全读取。Nexus 的 HTML `/admin/deployment` 页面会将写请求提交给受 CSRF 保护的 HTML 控制器。Agent/`member` 平面凭据与执行器凭据无法访问上述任一管理入口。后续的状态读取与进度流推送期间，服务端也会持续重新校验认证状态与管理员权限。

Nexus 将固定格式的管理命令委托给由 `NEXUS_DEPLOYMENT_SOCKET` 配置的安装层私有 Unix 套接字执行。Nexus 自身不持有 Docker 套接字、镜像仓库凭据、部署数据库表或后台升级任务。独立的安装管理进程会在 Nexus 停止或重启期间持久保存已被接受的升级任务。本接口的所有读取与命令均固定作用于 Nexus，既不管理 Agent 版本发布，也不暴露联合安装回执或日志；联合升级由安装层 CLI 负责，浏览器端不提供升级范围选择器。关于安装架构、镜像仓库、备份与 CLI 故障恢复，请参阅[升级指南](../../operate/status-logs-upgrades.md)。

## 资源 {#resources}

```text
GET /api/v1/admin/deployment
POST /api/v1/admin/deployment/release_check
POST /api/v1/admin/deployment/upgrades
GET /api/v1/admin/deployment/upgrades/{id}
GET /api/v1/admin/deployment/upgrades/{id}/log?cursor=...
GET /api/v1/admin/deployment/upgrades/{id}/stream?cursor=...
```

| 方法与路径 | 返回结果 |
| --- | --- |
| `GET /api/v1/admin/deployment` | `200 {"deployment": ...}`；仅读取本地观测状态 |
| `POST /api/v1/admin/deployment/release_check` | `200 {"deployment": ...}`，附带显式的版本解析与安装环境预检报告（含受阻结果） |
| `POST /api/v1/admin/deployment/upgrades` | `202 {"upgrade": ...}`，并在 `Location` 头返回持久化回执地址 |
| `GET /api/v1/admin/deployment/upgrades/{id}` | `200 {"upgrade": ...}` |
| `GET /api/v1/admin/deployment/upgrades/{id}/log?cursor=...` | `200 {"log": ...}`；有界日志窗口 |
| `GET /api/v1/admin/deployment/upgrades/{id}/stream?cursor=...` | 有界 SSE 观测窗口；断开后可重连同一操作 |

未配置套接字时，返回 `supported: false`、空 `sources`，且 `installed`/`candidate`/`preflight`/操作回执字段均为 `null`。已配置套接字但安装管理进程不可达时，返回 `503 updater_unavailable`；上述两种情况均无法通过其他 API 路由绕过并发起升级。若安装管理进程返回的是联合应用镜像列表，本客户端同样会将其视为不可用——请先更新独立的安装管理进程，再使用仅限 Nexus 的部署管理接口。包含非 Nexus 组件的升级选择会在进入本地 IPC 之前直接被拒绝。所有响应均不可缓存。

## 检查与选择候选版本 {#check-and-select}

版本检查的可选请求体为 `{"release_check":{"tag":"latest","backup":true}}`。省略请求体时默认选择 `latest` 并启用数据库备份；若要检查跳过备份的升级方案，请设置 `backup: false`。正式发布的版本号采用精确的 10 位数字 UTC `yyMMddHHmm` 格式（`%y%m%d%H%M`），例如 `2610080750` 代表 2026-10-08 07:50 UTC。年份为 `2000 + yy`，日历日期、小时与分钟必须合法。安装更新器会校验版本选择器，非法标签返回 `400 invalid_request`；不支持 Unix 秒级时间戳与 14 位数字标签。检查操作受有界镜像仓库超时约束，不会拉取镜像层或停止运行中的服务，同时会检查当前安装环境的升级前置条件。Nexus 为该套接字检查预留最长 120 秒超时，浏览器端最长等待 130 秒响应。普通的 `GET /api/v1/admin/deployment` 读取仅返回已保存的观测结果与本地备份可用性，绝不会运行 Docker 或访问远程镜像仓库。

`deployment` 对象包含以下字段：

- `supported`：当前 Nexus 实例是否配置了安装更新器。
- `sources`：Nexus 所配置镜像仓库的 `{name, reference}` 条目列表。
- `installed`：当前已知的已安装 Nexus 版本与镜像引用；未知时为 `null`。
- `candidate`：最近一次检查解析出的候选版本；若镜像仓库解析失败则为 `null`（安装预检受阻时仍会保留已成功解析的候选版本）。
- `preflight`：最近一次显式预检报告；尚未执行检查时为 `null`。
- `active_operation` 与 `last_operation`：仅限 Nexus 的操作回执对象，无记录时为 `null`。

已安装版本对象包含 `release` 与 `images`（每个镜像条目含 `name` 和 `reference`）；较早的旧镜像可能缺少已安装版本元数据。候选版本（`candidate`）额外包含 `checked_at`、可为 `null` 的 `source_revision` 以及可为 `null` 的 `source_url`。其镜像引用为不可变的当前原生架构清单摘要（manifest digest），例如 `registry.example/nexus@sha256:...`。这些镜像仅服务于 Nexus 本体及其后台 worker 进程。在 Docker 部署栈中对应单一 `nexus` 镜像，由其 `org.opencontainers.image.version` 标签标识所选版本号。Agent 容器可运行各自独立的版本，绝不会进入此选择范围。

`preflight` 预检报告包含必填的 `checked_at`、`ready`、`backup` 与 `checks` 字段。布尔值 `backup` 记录该次预检所使用的备份选项。每项检查（`checks` 元素）均包含必填的 `name`、`status`、`message`、`next_step`、`available_bytes` 与 `required_bytes` 字段。`status` 取值为 `passed`、`blocked` 或 `warning`；`next_step` 与两个字节数字段均可为 `null`，非空时字节数为非负整数。`name` 用于标识安装管理进程内置的固定有界检查项集合，Nexus 不对具体产品名称作特殊分支解释。

安装管理进程会检查原生平台 Nexus 镜像、Compose 配置、运行中的数据库，以及是否存在进行中或未解决的升级操作。勾选备份时，还会检查数据库体积及安装文件系统是否有足够的剩余空间容纳备份；跳过备份则会省略这些仅针对备份的检查项。Docker 镜像存储区容量以人工核查警告（`warning`）呈现。`warning` 可与 `ready: true` 共存；存在受阻项时 `ready: false`。只要预检流程执行完毕，即使结果为受阻（blocked）也会返回 `200`，以便调用方读取具体原因与后续处理建议（`next_step`）。在浏览器界面中，必须等预检报告就绪且其 `backup` 选项与复选框状态一致后才能点击升级；备份复选框默认勾选，更改勾选状态后需重新执行匹配的预检。安装管理进程会强制执行该一致性要求，并在真正启动升级前再次复查环境条件；已保存的预检报告并不保证后续环境状态未发生变化。

发起升级时，请发送一枚全新的 UUIDv7 `Idempotency-Key` 请求头以及所选候选版本：

```json
{
  "backup": true,
  "candidate": {
    "release": "2610080750",
    "images": [
      {"name": "nexus", "reference": "registry.example/nexus@sha256:<64 hex digits>"}
    ]
  }
}
```

请原样复制版本检查返回的完整 `release` 与 `images`（上方示例展示了 Docker 适配器下的 Nexus 镜像选择）。顶层可选布尔字段 `backup` 默认为 `true`，且必须与已通过预检的备份选项一致。浏览器端无法传入升级范围、Agent 选择器、Shell 命令、文件路径、镜像仓库覆盖参数、环境变量或 Compose 参数。发起操作的人类公开 ID 由 Nexus 根据当前已认证主体直接写入。

升级请求在返回 `202` 之前已完成持久化落盘。在回执保留期内，使用完全相同的幂等键、人类主体、候选版本与备份选项重放请求会直接返回已有操作；若请求体参数发生改变则返回 `409 idempotency_conflict`。若当前存在另一项进行中的升级操作则返回 `409 upgrade_in_progress`，且仅当该在途操作同样是纯 Nexus 升级时才附带 `error.operation_id`；联合安装升级同样会阻塞准入，但其回执与日志归安装层管理。存在未解决的中断或失败生命周期任务时返回 `409 recovery_required`。提交的候选版本与最新检查结果不再匹配时返回 `409 candidate_changed`。缺少预检、预检受阻或备份选项与预检不匹配时返回 `409 preflight_failed`——请先读取已保存报告并完成其 `next_step` 指引，再显式重新发起检查。

网络连接断开或响应不可用并不代表升级请求被拒绝。请先查询当前活跃回执或最近一次回执并核对幂等键；确需重试时，请使用完全相同的幂等键、候选版本与备份选项显式重试。浏览器会将这些精确的请求字段保存在 `sessionStorage` 中，直至确认已被接受的操作或收到明确拒绝响应。绝不要仅仅因为 Nexus 重启就生成新的幂等键。观测状态或重连流绝不会重新提交变更请求。

## 回执与升级进度 {#receipt-and-progress}

每份回执包含 UUIDv7 `id`、`idempotency_key`、可为 `null` 的 `actor_public_id`（通过 CLI 触发时为 `null`）、`target`、可为 `null` 的 `previous`、`phase`、`status`、`accepted_at`、`updated_at`、可为 `null` 的 `completed_at`、可为 `null` 的 `error`、可为 `null` 的 `recovery`、可为 `null` 的不透明 `log_cursor`、必填布尔值 `backup`，以及必填但可为 `null` 的 `database_backup`。`backup` 决策在接受升级时即被冻结，并在安装管理进程恢复中断任务时保持不变：为 `false` 表示显式跳过备份，此时 `database_backup` 保持为 `null`；为 `true` 但 `database_backup` 为 `null` 表示尚未记录到已完成的备份（包括在备份完成前即告失败的情形）。错误对象包含稳定的 `code` 与 `message` 字段。

当 `database_backup` 非空时，固定包含 `created_at`（ISO8601）、`size_bytes`（非负整数）与 `available`（布尔值）三个字段。安装层 CLI 通过回执 ID 定位对应备份文件。`available` 仅报告本地备份文件是否仍在保留期内，并不代表已执行过恢复演练。备份文件按保留策略清理后，其元数据仍可继续读取。该投影不包含任何文件路径、下载 URL、数据库内容或恢复操作入口；管理员权限不授予导出或恢复成员业务数据的能力。

升级阶段 `phase` 依次为 `accepted`、`preparing`、`draining`、`stopping`、`backing_up`、`migrating`、`activating`、`resuming`、`verifying` 与 `completed`。状态 `status` 取值为 `running`、`succeeded`、`failed` 或 `interrupted`。处于 `failed` 或 `interrupted` 状态的回执保留最后到达的阶段名称，该字段并不证明数据库迁移或新版本激活已经完成。

日志窗口响应包含 `entries: [{cursor, text}]`、`next_cursor` 以及 `operation`（当前回执对象）。省略 `cursor` 时从头开始读取。日志条目是受控的操作摘要，而非原始 Docker 输出或环境变量值；完整的数据库迁移诊断信息保留在对应命名容器的 Docker 日志中。翻阅下一窗口时请原样传入返回的不透明游标，切勿自行解析。空窗口仍会返回供后续轮询使用的游标。单次窗口最多包含 64 KiB 请求日志字节（为控制 JSON 响应体积可能更小）。安装层为每次升级操作最多保留 1 MiB 日志，并保留最近 20 份回执及其日志；已过期清理的回执返回 `404 not_found`。幂等键遵循相同的保留周期——切勿重放已过期的旧操作，应先检查当前安装状态再显式选择新的升级。

SSE 进度流复用与 REST 完全一致的回执与日志序列化结构。建立流连接及后续每次推送事件均要求操作者保持有效的人类管理员权限。`deployment.progress.v1` 事件携带 `{entries, next_cursor, operation}`，并以 `next_cursor` 作为 SSE 事件 ID；终态信息包含在 `operation` 对象内。`deployment.error.v1` 事件携带 `{code, message, operation_id?}` 并随即关闭当前流窗口。查询参数 `cursor` 优先于 `Last-Event-ID` 请求头。单次连接在 10 秒窗口内最多每秒采样观测 10 次；若本地 IPC 读取已启动，单次读取最多可额外等待 5 秒。服务重启或流窗口自然结束后，请携带同一操作 ID 与最新游标重连。浏览器退出登录或关闭标签页仅停止前端观测，不会中止已被接受的升级任务。当 Nexus 无法启动时，仍可使用安装层 CLI 的 `upgrade-status` 与 `upgrade-log` 命令查看进度。

`preparing` 阶段会先拉取已冻结摘要的 Nexus 镜像，随后才准备停止 Nexus 及其 worker。接着安装层关闭新的执行准入，并等待最长 5 分钟以排空（`draining`）正在运行的模型请求、已被认领的工具任务、运行中的内核工具以及进行中的供应商授权交换；已经发出的凭据刷新请求必须在停机前落盘保存新凭据对。排空期间 HTTP 服务保持可用以接收任务结果。排队中的工作与尚未回答的等待项保持持久化，其执行超时时钟在维护窗口期间暂停计时；用户主动暂停的 Run 保持暂停状态。如果活跃工作未能在时限内排空，系统会重新开放准入并在停止任何服务之前将本次升级标记为失败。正在等待另一个尚未启动任务的在途工作，可能需要先执行完毕后才能让下一次升级顺利排空。

尚未具备此平滑维护能力的旧版 Nexus 只能在没有任何活跃工作时执行升级；其首次升级不承诺活跃任务排空，安装管理进程会在停止服务前先行检查该条件。

排空完成后，若已接受的 `backup` 选项为 `true`，安装层会在执行数据库迁移前先保存一份纯数据库备份；若为 `false` 则直接进入迁移阶段。该备份不包含上传附件、应用程序文件、配置文件及加密密钥——完整的全量安装备份与恢复需使用安装层工具完成。回执、日志与进度流响应中均包含同一份备份元数据。

数据库迁移使用单一固定的保留容器执行，后续激活阶段不会重复启动迁移。激活阶段会继续保持维护准入闸门关闭，直至安装管理进程显式恢复等待中的工作；若升级中断，该闸门会一直保留以待人工恢复。只有在恢复准入之后，Nexus 的实际镜像身份、HTTP 健康检查以及所有必需的 worker 进程全部符合预期，整次升级才会判定为成功。更新器绝不会重置数据库或自动执行回滚。升级期间 Agent 容器与镜像保持不变，仅在 Nexus 重启窗口内暂时无法连接 Nexus。若数据库迁移失败或结果不确定，Nexus 及其 worker 将保持停止状态，等待运维人员显式介入恢复；旧版本镜像无法逆向回滚已执行的数据库迁移。

## 拒绝与错误码 {#refusals}

常规认证失败返回 `401`；已认证但不具备管理员权限返回 `403`。业务层消费的非法输入返回 `400 invalid_request`（Rails 参数结构错误遵循常规 Platform 错误封装）；未知回执或非 Nexus 回执返回 `404 not_found`；上文列出的各类状态冲突返回 `409`；远程版本元数据不可用返回 `503 release_unavailable`。底层传输故障可能返回非 JSON 响应。升级执行阶段发生的故障会记录在回执对象中，客户端不得因此自动重放已被接受的升级命令。
