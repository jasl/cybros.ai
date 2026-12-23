# 会话诊断导出

成员平面支持将单个可读的 Conversation 导出为 gzip 压缩的 UTF-8 JSON Lines 文件。可用于集中检查保留下来的消息、执行记录、封存请求、用量回执与事件流。附件原始字节仍通过需鉴权的[上传资源接口](uploads.md)获取。

## 路由 {#routes}

```http
GET /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_public_id}/export
```

## 下载导出文件 {#download-an-export}

### 端点 {#endpoint}

```http
GET /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_public_id}/export
```

### 请求 {#request}

使用普通的[成员凭据](../agent-api.md)。请求无请求体，也无过滤条件、分页或格式参数。`read` 与 `full` 访问级别均允许导出。已归档的 Conversation 依然可读并支持导出。

### 响应 {#response}

`200` 以流式附件返回 `application/gzip` 文件，文件名为 `conversation-{conversation_public_id}.jsonl.gz`，响应头带 `Cache-Control: no-store`。响应体本身即为 gzip 文件字节，不使用 `Content-Encoding`。该端点不支持 HTTP Range 或断点续传契约。

解压文件后，将每一行解析为一个独立的 JSON 对象。首条记录声明导出格式：

```json
{
  "type": "export",
  "format": "nexus.conversation.diagnostic",
  "version": 1,
  "conversation_public_id": "0199a000-0000-7000-8000-000000000001",
  "exported_at": "2026-10-15T12:00:00Z",
  "scope": "retained_conversation",
  "consistency": "observation_interval"
}
```

每条记录均携带 `type` 与目标 `conversation_public_id`。内容记录将其投影嵌套在对应的资源键名下。关联字段统一使用公开 UUID、Task key 与条目位置序号。

| 类型（`type`） | 投影内容 |
| --- | --- |
| `conversation` | 完整的 [Conversation](conversations.md) 投影 |
| `input` | 当前仍在[等候队列中的 Input](conversation-inputs.md) |
| `turn` | 有效[时间线上的 Turn](conversation-turns.md) |
| `variant` | 有效候选回答，含保留的提示词与回复正文 |
| `steer` | 单条保留的介入（steer）载荷、所属 Variant 及条目位置 |
| `run` | 可读 Run 的基础投影 |
| `execution_unavailable` | Variant 标识及执行明细缺失原因 |
| `task` | 现有的 [Task 详情投影](runs.md) |
| `graph_node`、`graph_edge` | 单个 Run 任务图节点与边投影 |
| `request` | 现有的[封存语义请求](conversation-context.md) |
| `usage` | 公开的 token 用量、耗时与回执归属信息 |
| `event` | 普通的[重放事件](conversation-feeds.md) |
| `end` | 完成时间戳及按记录类型汇总的条数统计 |

执行类记录通过 `turn_public_id`、`variant_public_id` 以及（适用时的）`run_public_id`、`task_key` 和 `model_invocation_public_id` 进行关联。缺失记录的原因取值为 `execution_details_pruned` 或 `unavailable`。

`usage` 记录保留公开的 token 计数、精确十进制成本金额、成本完整性标记与耗时指标。归属字段包含 `usage_record_public_id`、`model_invocation_public_id`、`attempt_ordinal`、`recorded_at`、`provider_id`、`catalog_model_ref`、`workload`、`purpose`、`status` 以及可选的 `error_code`。其中 `provider_id` 是供应商的字符串标识符。付款方余额、供应商凭据、原始供应商用量报文以及定价配置均不包含在内。

最后一条记录为 `type: "end"`，携带 `completed_at` 与 `counts`（计数值包含首条 `export` 记录和末尾 `end` 记录本身）。消费方必须完整结束 gzip 解压并读到这条 `end` 完成记录后，才能采信该导出文件。下载期间若发生连接中断或读取错误，可能留下截断的半成品文件；此时应直接丢弃并重新请求导出。一旦流式传输开始，中途故障无法将已发出的字节替换为 JSON 错误响应。

### 状态码 {#status-codes}

| 状态码 | 含义 |
| --- | --- |
| `200` | 已开始流式下载 gzip 文件 |
| `401` | 成员凭据未被接受 |
| `404` | 指定作用域下的 Conversation 不存在或不可读 |
| `429` | 触发普通请求速率限制 |

流式输出开始之前的错误遵循[通用 JSON 错误封装](../agent-api.md)。

## 导出范围与一致性 {#scope-and-consistency}

导出文件反映的是一个读取时间区间内的观测结果，既不是严格原子的时间点快照，也不是可重新导入的数据包。每个集合在枚举开始前会先冻结其上界。此后新写入的行可能被省略，而可变状态与保留期清理结果则以读取各分页时的实时状态为准。输入队列位置作为数据字段导出，当前排队顺序不决定导出枚举顺序。

有效时间线包含继承自父分支的历史、状态为 `hidden` 的轮次以及从模型上下文中排除的内容，但不包含已被隐藏抹除（`concealed`）的轮次和已删除的候选回答。候选回答记录包含仍存活的已被替换候选与失败候选。已物化的 Input 不再保留等候队列行：其保留的输入 UUID、提示词、正文以及已落地的介入指令（steers）均随对应的 Turn 和 Variant 一并保存。

能够读取继承来的历史文本，并不自动授予源会话 Run 执行明细的读取权限。Task、任务图与整次 Run 的请求仍须通过该源 Run 自身的读取权限检查；无权访问的源 Run 会生成一条 `execution_unavailable` 缺失记录。本身不拥有执行记录的普通消息轮次与历史分界轮次不会生成缺失记录。

[执行明细保留期清理](execution-retention.md)可以在保留最终回复正文与用量回执的前提下，清理已过期的 Task 与封存请求细节；导出文件会明确标记该清理缺口。事件记录遵循普通事件流的保留期和可见性语义，因此其中仍可能包含后来被隐藏或清理的内容预览片段。

导出的用量仅归属于目标 Conversation 本身，包含已被编辑覆盖的历史或已清理执行明细所产生的历史回执。继承前缀的源会话开销与派生的子会话开销均不计入。子智能体会话、侧边会话（Side）、记忆集合与键值存储目录、附件二进制字节以及私有凭据或认领（claim）状态均不会递归导出。不透明的用户文本、元数据与工具结果均保留其原始存储值。

## 恢复会话历史

```http
POST /agent_api/v1/workspaces/{workspace_id}/conversations/import
```

使用成员凭证和 `Idempotency-Key`。JSON 请求包含目标会话的常规创建选项
`conversation` 和按时间线顺序排列的 `history` 数组。每项需要 `role`
（user、assistant、system 或 tool）和字符串 `content`。assistant 可携带原始
`prompt`。可选字段为 ISO 8601 时间 `created_at`、`visibility` 和终态
`status`，默认值分别为导入时间、visible 和 completed。每次最多导入
1,000 条、1 MiB 历史记录。导入诊断文件时，请选取每个回合当前显示的版本。

成功后返回 201 创建回执。新会话使用新的标识和目标工作区的访问规则。导入是原子操作；
使用相同的键和内容重试会返回原回执。导入仅恢复文本。运行、工具调用、附件、审批和用量保留在诊断文件中。
