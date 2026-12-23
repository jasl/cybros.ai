# 供应商订阅授权

下文所有路由均要求活跃的人类 `owner` 或管理员通过 Platform API 发起调用。可使用 API Session 认证；Agent/`member` 凭据与执行器凭据均不可用。模型供应商 OAuth 独立于 Nexus 自身的设备连接授权流程，绝不会创建任何 Nexus 主体。当前支持的适配器为 `codex_subscription`；采用 API 密钥或无需凭据的供应商通道调用本组接口会返回 `409 authorization_not_supported`。

[Nexus 浏览器设置界面](../../operate/models-and-providers.md#codex-subscription-authorization)通过人类登录会话下的 HTML 表单调用相同的底层授权服务；下文 JSON 路由则保持其原有的 Platform 凭据要求。

## 读取当前授权状态 {#read-current-authorization}

```http
GET /api/v1/admin/model_providers/{id}/authorization
```

返回 `200`：

```json
{"authorization":{"provider_id":"codex_subscription","state":"pending","expires_at":null,"session":{"public_id":"<uuid>","kind":"device_start","state":"pending","progress":"awaiting_user","outcome":null,"expires_at":"2026-09-29T00:15:00Z","verification_uri":"https://auth.openai.com/codex/device","user_code":"TEST-CODE","owned_by_current_user":true}}}
```

`session` 为最近一条保留的授权会话，无记录时为 `null`。顶层 `state` 取值为 `missing | pending | authorized | reauthorization_required`；`expires_at` 为当前已安装凭据的过期时间，无凭据时为 `null`。在发起新一轮授权流程期间，既有凭据可能仍保持为 `authorized`——请等待当次新授权会话本身进入终态，切勿把顶层 `state` 当作本次授权流程的执行结果。

每个授权会话对象暴露 `public_id`、`kind`（`device_start | token_refresh`）、`state`（`pending | completed | failed | revoked | expired`）、已记录的进度标记 `progress` 以及可为 `null` 的结果码 `outcome`。会话级 `expires_at` 为设备码授权的截止时间，在尚未获取到设备码之前或处于 `token_refresh` 类型时为 `null`。`owned_by_current_user` 用于标明该会话是否由当前请求人类管理员本人发起，同时避免泄露其他成员的身份信息。

受长度约束的 `user_code` 与经安全校验的 `verification_uri` 仅对发起该次待处理 `device_start` 的人类管理员本人展示；在其他所有投影场景下，这两个字段均为 `null`。接口绝不暴露底层设备句柄、访问/刷新令牌、授权码、PKCE 材料、外部供应商账户身份、私有后台任务或原始供应商响应报文。进入终态的授权会话会立即清除内部机密字段，并在保留 30 天后被回收清理，清理后按 ID 精确读取将返回 `404`。无论是读取当前状态还是按 ID 精确读取会话，均无任何副作用：不加锁、不入队后台任务，也不发起任何上游供应商网络 IO。

## 启动或继续授权 {#start-or-resume}

```http
POST /api/v1/admin/model_providers/{id}/authorization
```

```json
{"command":{"restart":false}}
```

返回 `202 {"authorization_session": <session above>}`，并在 `Location` 响应头中指向 `/api/v1/admin/model_providers/{id}/authorization/sessions/{public_id}`。

```http
GET /api/v1/admin/model_providers/{id}/authorization/sessions/{public_id}
```

此按 ID 精确读取会话的接口返回 `200` 及相同封装结构；若会话不存在或归属于其他供应商，则返回 `404`。

发起授权时，该供应商通道可以处于禁用状态，甚至尚未创建策略行：`POST` 会在需要时自动创建一条处于禁用状态的策略锚点记录；待授权成功完成时，系统会在写入凭据的同一数据库事务内一并启用该供应商通道。仍在进行中或最终失败的授权流程不会启用供应商。若当前没有待处理会话，`POST` 会新建一次 `device_start`；若当前人类管理员本人已有未完成的 `device_start`，则会直接继续（resume）该会话，既不替换用户设备码也不重置截止时间。若当前存在进行中的后台令牌刷新，或存在由另一位管理员发起的待处理授权会话，请求将返回 `409 authorization_in_progress`。传入 `restart: true` 会显式作废取代任何待处理会话并开启一次全新的 `device_start`；省略 `restart` 时默认为 `false`。

授权会话的状态推进由 Nexus 后台 worker 负责，`POST` 请求本身不执行任何上游供应商网络 IO。精准的任务唤醒信号可缩短授权等待延迟，系统既有的定时巡检任务则负责兜底恢复丢失的唤醒信号与中断的工作；轮询时间间隔会在任务认领边界再次校验。`GET` 请求绝不会驱动授权流程推进。系统不提供公开的手工刷新、手工轮询、手工令牌交换或外部凭据导入接口。内部自动续期要求供应商通道处于启用状态，且续期过程绝不会修改通道的可用性开关。禁用供应商通道会一并取消未完成的授权流程，因此迟到的上游响应不会将其重新启用。外部授权服务端点由底层适配器固定内置。

本接口遵循启动/继续（start/resume）语义，而非精确响应重放或命令回执模式。当 `POST` 请求失败时，请勿自动重试：应先通过 `GET` 读取当前状态进行恢复判断，再视需要显式选择继续或 `restart` 重启。官方 SDK 对每次调用只发送一次 `POST`。创建请求限流为每位已认证人类管理员每 3 分钟最多 10 次。

## 清除授权 {#clear}

```http
DELETE /api/v1/admin/model_providers/{id}/authorization
```

在同一数据库事务内清除本地保存的 OAuth 凭据并吊销未完成的待处理授权任务。无论此前是否存有凭据，操作均返回 `200 {"authorization": <current projection>}`。供应商策略行及其通道启用状态保持不变。此操作不发起任何上游供应商网络 IO，也绝不会导入或共享宿主机的 Codex CLI 刷新令牌。
