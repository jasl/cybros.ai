---
description: "成员平面与执行器平面上挂载于任务的 WebRTC 信令交换与当前交互权限投影。"
---

# 任务实时信令（Task realtime）

显式支持交互的 Runner 处理函数（handler）可在其既有的 `ToolTask` 名下完成一次完整的 WebRTC Offer 与 Answer 交换。Nexus 仅负责存储单份有界握手状态并投影当前的实时交互权限，绝不转发终端输入或音视频媒体流。原有的任务认领（claim）、截止时间（deadline）、停止（Stop）与结果提交契约依然是唯一的执行权威。普通工具不会自动变为交互式工具。

## 路由 {#routes}

```http
GET /agent_api/v1/executor/inbox/{run_public_id}/{task_key}/realtime
PUT /agent_api/v1/executor/inbox/{run_public_id}/{task_key}/realtime
GET /agent_api/v1/workspaces/{workspace_public_id}/runs/{run_public_id}/tasks/{task_key}/realtime
PUT /agent_api/v1/workspaces/{workspace_public_id}/runs/{run_public_id}/tasks/{task_key}/realtime
```

## 读取 Runner 侧投影 {#read-the-runner-projection}

### 端点 {#endpoint}

```http
GET /agent_api/v1/executor/inbox/{run_public_id}/{task_key}/realtime
```

### 鉴权 {#authentication}

使用该 Runner 的执行器传输平面 Bearer 凭据及原始 `Claim-Token` 请求头。唯有该 `ToolTask` 当前确切的认领者可调用此入口；Agent 执行器与工具提供方执行器均无权调用。

### 请求 {#request}

无请求体。请勿将认领令牌放入 URL 查询参数中。

### 响应 {#response}

返回 `200` 及下文定义的投影结构。读取操作不会续期、结算或取消任务。

### 状态码 {#status-codes}

| HTTP | 错误码 | 含义 |
| --- | --- | --- |
| 200 | — | 返回当前投影（包括已关闭的交互状态） |
| 400 | `parameter_missing` | 缺少 `Claim-Token` 请求头 |
| 401 | `unauthorized` | 执行器传输凭据无效 |
| 404 | `not_found` | Run 或 `ToolTask` 不存在或已软删除 |
| 409 | `not_claimant` | 非当前认领 Runner 或原始认领已变更 |
| 429 | `rate_limited` | 触发限流，请按响应指示的延迟时间后重试 |

## 发布 Offer {#publish-an-offer}

### 端点 {#endpoint-1}

```http
PUT /agent_api/v1/executor/inbox/{run_public_id}/{task_key}/realtime
```

### 鉴权 {#authentication-1}

使用与读取接口相同的执行器 Bearer 凭据及原始 `Claim-Token` 请求头。

### 请求 {#request-1}

```json
{
  "connection_id": "01900000-0000-7000-8000-000000000099",
  "previous_connection_id": null,
  "sdp": "…"
}
```

`connection_id` 为新生成的全小写 UUIDv7。`sdp` 为已完成候选收集（complete gathered）的完整 Offer，上限为 65,536 UTF-8 字节，必须以 `v=0` 开头且包含唯一一种 SHA-256 DTLS 指纹（允许重复出现完全相同的指纹行）；不支持渐进式 Trickle ICE 候选。底层 WebRTC 实现负责校验 SDP 其余部分，并原样接收这批经鉴权的精确字节。

首次发布 Offer 时省略 `previous_connection_id` 或传 `null`。如需替换既有握手，请先读取当前投影并在此处填入被替换握手的 `connection_id`——这一“比较并替换（compare-and-replace）”规则无需依赖客户端时钟同步即可防止网络延迟的旧请求覆盖新连接。使用相同的 `connection_id`、完全相同的 `sdp` 以及原始执行器凭据重试是幂等的；在同一 `connection_id` 下提交不同的 Offer 会被拒绝。替换握手前请先关闭旧连接的输入入口。

### 响应 {#response-1}

返回 `200` 及当前投影（在 Agent 应答前通常为 `waiting`）。发布信令握手不能启动新工具、获取任务认领或复活已取消的任务。

### 状态码 {#status-codes-1}

除适用上文读取接口的错误码外，`400 parameter_invalid` 拒绝非法连接 ID 或 SDP，`409 signal_conflict` 拒绝已变更或过期的握手前置条件，`409 realtime_unavailable` 拒绝已过期、已暂停、已停止、无权限或处于维护阻断状态的执行。

## 读取 Agent 侧投影 {#read-the-agent-projection}

### 端点 {#endpoint-2}

```http
GET /agent_api/v1/workspaces/{workspace_public_id}/runs/{run_public_id}/tasks/{task_key}/realtime
```

### 鉴权 {#authentication-2}

使用实际执行该任务的 Agent 所属成员平面凭据。对于命名 Agent（named Agent），由其当前应用所有者代为访问：两个身份都必须继续保有写入权限，且该命名 Agent 必须继续保有执行资格。人类成员或无关的其他 Agent 无法挂载接入。常规工作区与 Run 可见性规则最先生效。

### 请求 {#request-2}

无请求体。执行器传输凭据不能替代成员平面 Bearer 凭据。

### 响应 {#response-2}

返回 `200` 及相同的投影结构（当允许挂载时包含 `offer_sdp`）。

### 状态码 {#status-codes-2}

`401 unauthorized`、`403 not_authorized`、`404 not_found`、`410 execution_details_pruned` 与 `429 rate_limited` 遵循成员平面通用规则。只要调用方具备读取该入口的权限，非活跃状态的交互依然返回 `200` 投影。

## 应答 Offer（Answer） {#answer-an-offer}

### 端点 {#endpoint-3}

```http
PUT /agent_api/v1/workspaces/{workspace_public_id}/runs/{run_public_id}/tasks/{task_key}/realtime
```

### 请求 {#request-3}

```json
{ "connection_id": "01900000-0000-7000-8000-000000000099", "sdp": "…" }
```

传入当前 Offer 的 `connection_id` 以及遵循相同 SDP 约束、已完成候选收集的完整 Answer。提交 Answer 所使用的成员凭据将与本次握手强绑定：若更换成员凭据，必须由 Runner 重新发起新 Offer；后续权限轮询刷新绝不会静默替换对端绑定的凭据。

### 响应 {#response-3}

返回 `200` 及最新投影。使用同一凭据重复提交完全相同的 Answer 保持幂等。

### 状态码 {#status-codes-3}

适用成员读取接口错误码。`400 parameter_missing` 或 `parameter_invalid` 拒绝格式错误的输入；`409 signal_conflict` 拒绝过期的 `connection_id` 或篡改已接受的 Answer；`409 realtime_unavailable` 拒绝执行状态或原始凭据已不再允许挂载的握手。

## 投影结构与权限时间窗 {#projection-and-permission-window}

```json
{
  "realtime": {
    "status": "active",
    "reason": null,
    "connection_id": "01900000-0000-7000-8000-000000000099",
    "offer_sdp": "…",
    "answer_sdp": "…",
    "max_age_ms": 1000
  }
}
```

| 状态 | 含义 |
| --- | --- |
| `waiting` | 尚未发布 Offer，或尚未收到已接受的 Answer |
| `active` | 原始认领、双端原始凭据与当前执行状态均允许实时交互 |
| `paused` | Run 处于暂停（Pause）或系统维护阻断了实时交互 |
| `closed` | 凭据吊销、截止时间到期、认领变更或执行终止永久关闭了当前连接 |

唯有 `active` 授予交互权限；遇到任何未知状态值一律按无权限处理。非 `active` 状态下 `max_age_ms` 恒为 `0`；`active` 状态下最大为 `1000` 毫秒，并受双端原始凭据过期时间与任务截止时间的下限截断。客户端必须在**发出 HTTP 请求之前**启动本地单调时钟计时——延迟到达的响应绝不能从收到响应那一刻起再额外多给一整秒窗口。挂载期间 Runner 每 500 毫秒轮询一次；网络错误、超时与 `429` 响应绝不刷新本地权限时间窗（遇到限流时遵循 `Retry-After`，同时让本地权限闸门照常独立自然过期）。成员平面与执行器平面针对这组端点按“凭据 + 操作”各自拥有独立的每分钟 3,000 次请求限流桶。

rho 的浏览器端通过成员平面 HTTP 读取完成握手发现与断线恢复。一旦对端连接建立，浏览器会直接通过同一个已认证的 WebRTC 对端观测 Runner 剩余的权限窗口，无需在前端重复轮询完整的 Nexus 权限接口；而 Runner 侧获取的投影本身始终经过 Nexus 对双端原始凭据及全部执行权限的完整核验。当部署环境配置了 `NEXUS_ICE_SERVERS` 时，`realtime` 投影还会附带 `ice_servers`（`[{ "urls": […], "username"?: "…", "credential"?: "…" }]`），以便本地未单独配置 ICE 列表的内网 Runner 与浏览器自动继承共享的 STUN/TURN 中继。

### 对端中继权限探测 {#relayed-permission}

rho 传输层会在通道 ID `1` 上协商一条有序的 `permission` DataChannel，与通道 ID `0` 上的应用业务数据通道隔离。权限观测不解析应用层载荷，也不授予任何额外的工具执行能力。

浏览器发送一个范围在 `1` 至 `2**53 - 1` 之间、最长 16 字节的 JSON 整数随机挑战值（`nonce`），同一时刻仅保留一个在途探测（正常每 250 毫秒发送一次，超过 500 毫秒未获应答则用新探测替换）。Runner 处理函数返回一个仅包含其当前**剩余**原始权限窗口的 JSON 文本对象 `{"nonce": 1, "max_age_ms": 750}`。底层辅助进程至多保留一个待应答 `nonce`，不维护任何独立授权状态；响应长度上限为 128 个字符，剩余预算限制在 `0..1000`。

浏览器仅接受当前活跃对端针对最新在途 `nonce` 返回的应答，并将本地权限到期时刻设为**浏览器自身发出该次探测时的单调时钟时刻**加上返回的剩余时长（从而扣除整个往返网络延迟，绝不因中继而延长权限）。权限为零、已过期或缺失时会立即隐藏媒体画面并阻断输入；迟到的回包或已被替换旧对端的回包无法重启权限窗口。Runner 侧继续独立强制执行其自身的本地权限闸门。对端断开后自动回退至 HTTP 握手发现。不绑定执行上下文的低层适配器仍要求其调用方自行执行常规的成员平面权限检查。

在每一次接收新输入、采集画面或发送媒体帧之前，都必须检查本地权限时间窗。一旦窗口过期或进入 Pause 暂停，应立即停止读写并清空待处理输入/输出缓冲区，同时保留现有的处理函数与底层系统资源；待网络短暂抖动恢复或解除暂停后，凭新的有效 `active` 投影即可在原握手上无缝继续。收到明确的 `closed` 响应或发生对端身份不匹配则会永久关闭该次握手；轮换更新凭据后必须重新发布新 Offer；重建 `PeerConnection` 同样必须发布全新 Offer。严禁重放未经确认的历史输入。

`reason` 提供当前拒绝交互的诊断原因：`offer_required`、`answer_required`、`execution_paused`、`execution_ended`、`deadline_passed`、`not_authorized`、`claim_changed`、`executor_credential_revoked` 或 `member_credential_revoked`（仅供诊断，并非新的任务状态）。处于 `closed` 或 `paused` 时两个 SDP 字段均为 `null`；首次发布 Offer 前 `connection_id` 为 `null`。

所有响应均携带 `Cache-Control: no-store`。信令数据在静态落库时加密存储，不包含在常规任务/结果投影中，且从请求参数日志中脱敏剔除。单份当前握手记录随所属任务清理一并移除，不保留历史信令流水或逐包事件。

## Runner 集成 {#runner-integration}

`rho-env` 在既有工具处理函数内部暴露 `context.realtime`。工作协程调用 `offer(sdp:)` 后，由现有的控制反应器负责完成信令发布与后续周期性权限读取。返回值即为初始投影；通过 `snapshot` 读取对端 Answer，并在执行每一个动作前调用 `allowed?` 校验权限。在处理函数显式发起 `offer` 之前，实时桥接器保持静默空闲，不会主动实例化 WebRTC 栈或操作系统资源。具体的对端校验、有界队列与原生资源清理归你的传输适配器负责。

针对字节流 DataChannel 场景，`rho-env` 还提供了可选的 `rho/env/webrtc_transport` 适配器。可在已安装 gem 的 `transport/` 目录下使用 `go.mod` 指定的 Go 版本执行 `go build -o /your/bin/rho-webrtc .` 编译其 Pion 辅助二进制。常规 Runner 启动既不会加载该适配器，也不依赖安装 Go 环境。该辅助进程通过私有标准输入输出（stdio）接收 ICE 服务器配置，不持有任何 Nexus 凭据，也不监听任何 HTTP 控制端口。

在处理函数内部实例化 `Rho::Env::WebrtcTransport.new(executable: path, context: context)` 并调用 `connect(servers: ice_servers)`。ICE 服务器条目使用标准 WebRTC 的 `urls`、`username` 与 `credential` 字段；默认同时允许直连与 TURN 中继候选，传入 `relay: true` 则强制仅走 TURN 中继。`connect` 会基于原始认领发布新 Offer 并等待成员侧应答。成员侧适配器调用 `answer(sdp:, servers:, relay:)` 生成应答后，通过 `TasksContext#answer_realtime` 发布该 SDP。不传 `context` 的无上下文适配器仅作为底层传输对端，其调用方在收发数据前必须自行执行成员平面权限校验。

`poll` 返回 `data`（二进制字符串数组）、`ready` 布尔标志、连接 `state` 以及选中的候选对 `pair` 类型。挂载期间应持续调用 `poll`（包括权限暂时不可用期间），并在将每块收到的输入写入底层操作系统资源前的最后一刻检查 `context.realtime.allowed?`。`send_bytes` 内部自动检查权限，无权限时返回 `false`。单个数据块最大 16 KiB；辅助进程最多缓冲 4 个入站数据块与 64 KiB 出站 DataChannel 数据。缓冲区溢出或底层传输不可用会抛出 Runner 异常，任何输入均不会自动重发；在当前这段连续未中断权限窗口建立之前收到的排队输入会被直接丢弃。

如需开箱即用的断线自动重连恢复，可加载 `rho/env/webrtc_connection` 并创建 `Rho::Env::WebrtcConnection.new(executable: path, context: context, servers: ice_servers)`。在既有处理循环中直接调用 `poll` 即可自动发起首次 Offer 并推进握手状态机，对外暴露相同的 `poll`、`send_bytes` 接口外加 `connection_id`。一旦检测到对端断开或失败、传输不可用或握手超时，它会自动关闭旧辅助进程并在原始任务认领下发布全新 Offer：首次尝试采用自动 ICE 策略；后续重连尝试在配置了 ICE 服务器时会自动收窄为仅使用 TURN 中继候选（请为此回退路径提供可用的 TURN 凭据）。失败退避间隔依次为 1、2、4、8 秒；等待 Answer 与建立连接各有 10 秒超时上限。成员端只需持续观测该任务的信令投影、关闭旧对端并应答每一个新出现的 `connection_id` 即可，全程无需启动新的工具任务。

`ready: false` 时处理函数应按自身业务策略丢弃或暂存输出；底层连接适配器绝不跨重连代数缓存字节，也绝不重发结果未知的输入。收到明确的权限关闭（`closed`）会立即停止重连恢复；短暂权限超时仍仅作字节收发门控。任务取消会通过原执行上下文立即中断辅助进程 IPC 与握手等待。收集 ICE 候选生成 Offer 最长可能占用单次 `poll` 达 10 秒，内部不额外派生后台传输线程。

务必在处理函数的 `ensure` 块中关闭适配器。底层伪终端（PTY）、任务认领与 Stop 清理由处理函数自身统一持有；适配器绝不自行创建或重启操作系统资源。该字节传输层本身不包含终端工具定义、终端前端 UI 或 Windows PTY 实现，也不留存历史输出；如需断线恢复终端屏幕内容，请组合使用下方的流式封装。

### 输出恢复 {#output-recovery}

加载 `rho/env/webrtc_stream` 包装既有的 `WebrtcConnection`：

```ruby
stream = Rho::Env::WebrtcStream.new(connection: connection, context: context)
# Inside the original handler loop:
packet = stream.poll
packet.data.each do |bytes|
  written = context.realtime.allowed? ? writer.write(bytes) : 0
  stream.acknowledge_input(written)
end
# Pass every PTY read here, including when packet.ready is false.
stream.write_output(output_bytes)
# In the handler's existing ensure, alongside its own PTY cleanup:
stream.close
```

该滑动窗口仅保存在当前处理函数的进程内存中，默认上限为 256 KiB 且最多 256 个数据块（可通过 `window_bytes:` 调整字节上限）；任一容量超限时按整块淘汰最老的数据。保留的输出不会随空闲时间流逝而过期，因此用户刷新浏览器页面或重新启用终端插件后，仍能完整恢复空闲 Shell 的当前画面；但它并非持久化日志，处理函数退出后即随之销毁。经历多次对端重建的新连接共享同一个内存窗口，并继续沿用原有的 PTY、任务认领、截止时间与 Stop 清理路径。

如果客户端游标已落后掉入被淘汰的不可用区间，系统会显式下发一条缺口（`Gap`）通知并将游标直接跳至当前保留的最老块之后，避免实时查看器在海量输出洪峰下反复追逐早已被淘汰的旧块；仍落在保留区间内的游标则按严格字节顺序继续重放。内置终端处理函数还将每次 PTY 读取节流为每 10 毫秒迭代最多 16 KiB，WebUI 也在前端渲染器消费完当前帧后再请求下一帧。

成员端应在整个任务生命周期内跨对端重建复用同一个 `WebrtcStream::Receiver` 实例：对端就绪后，通过底层对端的 `send_bytes` 发送 `receiver.resume`；将收到的每个数据块喂给 `receiver.receive(bytes)` 并按顺序消费返回的事件；消费完一帧输出后再次发送 `receiver.resume` 请求下一帧。若迟迟未收到响应，可按有界间隔（例如 500 毫秒）重试这一幂等的游标拉取请求（因为当 Runner 侧权限窗口短暂不可用时请求可能被丢弃）——但**切勿**对输入指令执行此类重试。终端输入通过 `receiver.input(bytes)` 封装成帧，单块输入上限为 8 KiB。使用该分帧流协议时通信双方必须统一使用上述方法，不可将裸终端字节与协议帧混发。

`Output` 事件携带字节偏移量 `offset` 与二进制 `bytes`；`Gap` 事件携带不可用的左闭右开字节区间 `from...to` 以及默认展示提示文本 `message`（例如 `"Output gap: 32768 bytes are unavailable."`——这是协议元数据而非 PTY 输入）。rho 的浏览器终端查看器遇到不可恢复缺口时会清空当前屏幕与回滚缓冲区，并展示一条清屏横幅提示（而非生硬展示字节数），原底层 Shell 继续正常运行。`Receiver` 会自动裁剪重复或重叠的输出区间，并在向调用方返回事件时推进内部偏移量；请务必消费完当前批次所有事件后再请求更多帧或复用游标。注意偏移推进仅代表数据已送达调用方内存，不代表前端已完成渲染或已落盘存储。每个 `Receiver` 实例绑定单一任务流，严禁跨不同任务复用。

每次游标请求最多返回一帧 `output` 或 `gap`（单帧输出上限 8 KiB）；若当前尚无新输出，该请求会在本地挂起等待，直至后续某次 `poll` 读到新数据——以每帧一次往返的代价严格限制慢速消费者在途积压的数据量。底层传输发送成功并不会清除 Runner 内存窗口中的保留字节：重连换上的新对端可从 `Receiver` 真实消费到的偏移量无缝续传，包括断连检测生效前在半途丢失的数据。

输出捕获与历史重放均受同一套原始交互权限管控：在当前无权限期间传入 `write_output` 的字节仍会推进全局偏移计数，但**不会被留存入窗**，事后恢复时该区间会报告为 `Gap` 缺口而绝不泄露无权限期间的输出；此前在有权限期间捕获的内容也唯有在当前权限有效时才允许重放。每次追加与轮询都会检查过期状态；收到明确的权限关闭（`closed`）会立即清空全部保留内容，处理函数执行 Stop 或进入 `ensure` 时同样会清空内存窗口并关闭连接。输出恢复机制绝不会重放任何历史输入，也不会启动新的任务执行。

DataChannel 帧均为 JSON 对象，整体受底层传输 16 KiB 单条消息上限约束：

| 方向 | 帧类型 | 字段 |
| --- | --- | --- |
| Member → Runner | `resume` | `type`、非负字节偏移量 `offset` |
| Member → Runner | `resize` | `type`、整数列数 `cols`（2–500）、整数行数 `rows`（2–200） |
| Member → Runner | `input` | `type`、正整数 `id`、Base64 编码的 `data` |
| Runner → Member | `output` | `type`、字节偏移量 `offset`、Base64 编码的 `data` |
| Runner → Member | `gap` | `type`、起始字节 `from`、结束字节 `to` |
| Runner → Member | `receipt` | `type`、`id`、`sequence`、`status`、字节计数 `bytes` |

偏移量与输入 ID 上限均为 `2**53 - 1`；超出当前已捕获输出末尾的 `resume` 请求会被拒绝。Base64 载荷解码后包含 `1–8192` 个原始字节。上述数据帧仅在完成双向认证的 WebRTC 对端之间点对点传输，绝不流经 Nexus HTTP 或 Action Cable。成员端调用方必须严格执行本地权限时间窗检查（无论通过 HTTP 直接读取还是通过上文的有界对端中继获取）。

终端查看器在完成 `resume` 后以及每次视口尺寸变化时发送当前网格行列数；Runner 仅在该对端已就绪、已完成 `resume` 且当前权限有效时才会应用 `resize`。调整窗口尺寸仅作用于既有 PTY，不产生新任务，也无需返回输入回执；重连的新对端会再次发送当前尺寸。内置终端工具会在首位获授权查看器完成 `resume` 之后才启动底层 Shell 进程，确保初始命令提示符与后续输出一样在有效权限保护下被完整捕获。

### 输入回执 {#input-receipts}

每次只发送一个输入数据块，等待收到其 `written` 回执后再发送下一块。输入 `id` 在单个对端连接内单调递增；Runner 处理函数则在其整个生命周期内跨对端重建分配单调递增的全局 `sequence`。Ruby 端 `Receiver` 会自动生成输入 `id`，并将 `Receipt` 事件与输出/缺口事件一并返回。

`received` 表示 Runner 已收到并接纳该块输入，`bytes` 等于输入字节长度；`written` 表示底层 PTY 写入器实际写入了多少字节（`0` 至输入字节长度之间）。处理函数在完成写入后必须调用 `acknowledge_input(actual_bytes_written)`，且写入器在阻塞等待或分段写入期间必须重新核验当前权限。注意这两种回执仅确认字节已写入 PTY，均不证明某条 Shell 命令已经启动、跑完或执行成功。

rho 的终端面板会在界面上直观呈现这几档确认状态：它在本地最多保留一个在途已发数据块外加一个尚未发出的 8 KiB 键盘输入批次（后者保留按键产生时的原始权限截止时间），即使输出渲染正忙也不会阻塞回执处理。一旦发生权限过期、连接断开、对端替换、Stop 或主动分离，面板会立即丢弃未发出的缓冲输入，并将尚未收到确认的在途输入标记为“投递结果未知”——因为回执丢失时输入字节可能已经在远端生效，重连后**绝不自动重发**，且旧对端迟到的回执也无法确认新连接上的输入。如果发出输入后 5 秒内仍未收到 `written` 回执，面板同样会标记状态未知并主动关闭当前对端，触发远端处理函数替换新连接（此操作不会取消底层 `ToolTask`）。输入回执不设重放窗口或持久化账本，也绝不会续期交互权限。

任务停止（Stop）依然遵循标准的[认领恢复机制](executor-inbox.md)：当 `ExecutionContext` 被取消时，实时桥接器立即关闭权限闸门；单纯的短暂权限窗口过期绝不会触发取消或释放本地工作池并发槽位。处理函数在既有的取消 / `ensure` 路径中关闭对端并回收自身系统资源；注意服务端接受 Stop 请求本身并不证明某个不可中断的原生系统调用已经立即退出。

SDK 绑定方法：Ruby 提供 `ExecutorTaskContext#offer_realtime` / `#realtime` 与 `TasksContext#answer_realtime` / `#realtime`；TypeScript 提供 `offerRealtime` / `realtime` 与 `answerRealtime` / `realtime`；Rust 提供 `offer_realtime` / `realtime` 与 `answer_realtime` / `realtime`。各语言 SDK 方法仅承载信令交换与权限投影，不内置音视频媒体、PTY 或远程桌面传输实现。
