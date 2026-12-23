# Agent API 键值存储（Store entries）

状态：已正式上线的 Agent API 资源。

键值存储条目（Store entries）是挂载在三类宿主之上的有界、带命名空间的 JSON 当前值存储：工作区（Workspace）、会话（Conversation）以及当前操作主体自身（Profile）。每个宿主最多容纳 64 个条目，在同一宿主内按 `(namespace, key)` 逻辑唯一，单个值受 1 MiB 快照大小上限约束；三类宿主共用完全一致的请求体、投影结构与状态码映射。

存储条目属于业务数据而非管理元数据：任何具备有效数据访问权的主体均可读取；写入则要求目标宿主处于活跃（live）状态；在专属工作区（dedicated Workspace）或其下属会话上，标识符不匹配的其他 Agent 会受到写入围栏拦截，但读取权限保持正常。键值存储是**应用私有状态（application-private state）**：没有任何通用原始存储内核工具或提示词组装块会将其条目当作记忆暴露给大模型。应用自身的领域工具或操作可以在常规授权与输出契约下按需读取自己的键值存储并返回特定业务状态——这正是键值存储与[会话记忆](conversation-memory.md)的核心边界。

键值存储的读取与写入共享**每个调用方在每类资源上每分钟 6,000 次请求**的速率配额，并遵循通用的宽泛 IP 兜底限流及 `429` / `Retry-After` 契约。

## 路由 {#routes}

```http
GET    /agent_api/v1/workspaces/{workspace_id}/store_entries
POST   /agent_api/v1/workspaces/{workspace_id}/store_entries
GET    /agent_api/v1/workspaces/{workspace_id}/store_entries/{store_entry_id}
PATCH  /agent_api/v1/workspaces/{workspace_id}/store_entries/{store_entry_id}
DELETE /agent_api/v1/workspaces/{workspace_id}/store_entries/{store_entry_id}?lock_version=...
GET    /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/store_entries
POST   /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/store_entries
GET    /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/store_entries/{store_entry_id}
PATCH  /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/store_entries/{store_entry_id}
DELETE /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/store_entries/{store_entry_id}?lock_version=...
GET    /agent_api/v1/profile/store_entries
POST   /agent_api/v1/profile/store_entries
GET    /agent_api/v1/profile/store_entries/{store_entry_id}
PATCH  /agent_api/v1/profile/store_entries/{store_entry_id}
DELETE /agent_api/v1/profile/store_entries/{store_entry_id}?lock_version=...
```

- URL 路径直接决定目标存储归属哪个宿主，请求与响应体中不携带宿主字段。每个宿主的列表严格只包含自身名下的条目——会话级条目不会出现在所属工作区的键值存储中，反之亦然。
- 在错误的宿主路径下访问某个条目 ID 会直接返回 `404`（与记录不存在表现完全一致）；已软删除（tombstoned）的工作区或会话同样表现为 `404`。处于已归档（archived）回收站中的工作区或会话仍允许浏览读取，但拒绝一切写入。
- 列表按 `(namespace ASC, key ASC)` 搭配不透明复合游标进行键集分页；`limit` 默认为 25，取值范围 `1–100`。非整数、小于 1 或大于 100 的参数值均返回 `400 parameter_invalid`。
- 列表投影（Basic）省略 `value` 字段；单条读取、创建与更新均返回完整 `value`（Full）。拆分 Basic / Full 两种投影结构使得列表省略值与实际存储了 JSON `null` 的条目清晰可辨。
- 任何可浏览的宿主均开放读取；写入操作则要求宿主处于活跃状态。

## 归属边界 {#whose}

个人档案存储（`profile/store_entries`）严格对应**当前认证用户自身的行**：某个 Agent 访问 `profile/store_entries` 读写的是该 Agent 自己的私有存储，而非其人类监护人（steward）的存储；人类监护人访问的则是其本人的存储——每个主体各自独立维护客户端私有状态，绝不会在同一监护人名下的多个 Agent 之间共享 64 条配额上限或命名空间。[个人记忆集合](profile-memory.md)遵循同样的隔离原则：Agent 对应其自身的 `agent/` 文档，人类成员对应其自身的 `user/` 文档，Agent 不会继承监护人的个人文档。主体读写自身行不设专属围栏，且永远无法触及其他主体的个人存储。

## 创建与幂等性 {#create-and-idempotency}

三类宿主上的 `POST` 创建请求均强制要求携带客户端生成的 `Idempotency-Key` 请求头，幂等回执归属各自宿主管理：

- **Workspace（工作区）** —— 存入 `workspace_command_receipts`（与创建工作区一致）：24 小时精确重放窗口，请求摘要绑定宿主身份；同一幂等键搭配不同请求摘要返回 `409 idempotency_envelope_mismatch`。
- **Conversation（会话）** —— 存入 `conversation_command_receipts`，幂等键按单个会话隔离：在同一工作区的两个不同会话上使用同一个幂等键会生成两份独立回执，绝不会跨会话串台重放；同样适用 24 小时重放窗口与摘要不匹配校验。
- **Profile（当前主体）** —— 不保存命令回执：使用同一 `(namespace, key)` 重复发起创建会直接返回 `409 key_taken` 而非重放原响应——唯一索引与 `lock_version` 本身已构成完整的并发收敛契约。此时 `Idempotency-Key` 请求头仍为必填并执行长度校验。

回放前始终先通过调用方当前的权限范围解析宿主——若已失去访问权限或宿主已被软删除，直接返回 `404`。工作区与会话宿主上的 StoreEntry 创建响应携带 `Idempotency-Replayed: false` 响应头；命中精确回执重放时保留原 `201` 状态码与响应体，并返回 `Idempotency-Replayed: true`。主体个人存储创建不使用回执重放，因此不返回该响应头。

请求体（`store_entry`）包含必填的 `namespace`、必填的 `key` 与必填的 `value`（JSON `null` 是合法的存储值）。`PATCH` 在必填的乐观锁版本号 `lock_version` 保护下整值替换 `value`。

## 分叉复制与回收 {#fork-and-collection}

分叉（fork）会话时，源会话当时的键值存储条目会作为全新的独立当前值复制一份到子会话中（`lock_version` 重置为 `0`，分配新公开 ID）：因为键值存储行是可变状态，绝不像记忆集合那样通过共享引用指针挂载。工作区条目随工作区物理回收一并清理；会话条目随所属会话清理回收；而主体个人存储条目仅绑定账户生命周期——即便该主体使用过的所有工作区都已删除，其个人存储依然保留。

## 投影结构 {#projections}

StoreEntry Basic（列表返回）：
`public_id, namespace, key, lock_version, created_at, updated_at`。

StoreEntry Full（单条详情、创建与更新返回）在此基础上增加 `value`。

## 状态码映射 {#status-mapping}

| 结果情形 | HTTP 响应 |
| --- | --- |
| 创建成功 | `201`，Full 完整投影 |
| 更新成功 | `200`，Full 完整投影 |
| 删除成功 | `204`，空响应体 |
| 宿主或条目不可达、工作区或会话已软删除 | `404 not_found` |
| 标识符不匹配的 Agent 写入专属工作区或其下属会话 | `403 workspace_agent_identifier_mismatch` |
| 仅具只读（`read`）权限的主体写入会话存储 | `403 not_authorized` |
| 在非活跃工作区上执行写入 | `409 workspace_not_active` |
| 在已归档会话上执行写入 | `409 conversation_archived` |
| `lock_version` 乐观锁版本过期 | `409 stale_object` |
| 试图在单个宿主上创建第 65 个条目 | `409 entry_limit_reached` |
| 同一宿主下 `(namespace, key)` 重复，或重试个人档案存储创建 | `409 key_taken` |
| `value` 超出 1 MiB 信封上限 | `413 content_too_large` |
| 其他字段格式或校验失败 | `422 validation_failed` |
