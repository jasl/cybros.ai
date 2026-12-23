# Agent API v1：工作用量与延迟分析（Work analysis）

工作分析查询在调用方当前可读的工作范围之上提供维度分组、Top N 排行与耗时百分位数统计。该接口遵循[通用鉴权与错误契约](../agent-api.md)，与轻量的[工作用量报表](work-report.md)相互独立；只读查询不会修改任何用量记录或计费结算状态。

## 路由 {#routes}

```http
GET /agent_api/v1/work_analysis
```

## 读取工作分析 {#read-work-analysis}

### 请求 {#request}

| 查询参数 | 含义 |
| --- | --- |
| `workspace_public_id` | 可选的可访问工作区 UUID |
| `agent_public_id` | 可选的 Agent UUID |
| `from`, `to` | 定义精确左闭右开时间窗 `[from,to)` 的 ISO 8601 时间戳 |
| `provider_id`, `catalog_model_ref`, `workload`, `status` | 可选的精确匹配模型用量回执过滤条件；留空表示不过滤 |
| `group_by` | 分组维度：`provider_id`（默认）、`catalog_model_ref`、`workload` 或 `status` |
| `rank_by` | 排序指标：`request_count`（默认）、`total_tokens` 或 `cost_amount` |
| `limit` | 返回的模型分组数与工具名数量上限，默认 `10`，取值范围 `1–50` |

时间边界参数必须同时传入或同时省略；省略时自动选择最近 7 个完整的 UTC 自然日。不带时区偏移的时间戳按 UTC 解析。最大允许时间跨度为 90 天。起止边界无需对齐到整点或整日，服务端不会对传入的时间边界做取整对齐。本接口不提供 `unit` 时间分桶参数，也不返回时间序列；超宽时间窗会直接拒绝而非截断。传入 `unit` 或非标量的模型过滤参数会返回 `400 parameter_invalid`，绝不会静默篡改调用方请求的筛选条件。

响应中的 `from` 与 `to` 使用保留六位小数的 UTC ISO 8601 格式以精确还原实际应用的数据库查询时间窗（这是对常规时间戳编码精度的显式例外）；而 `as_of` 仍保持通用的时间戳编码格式。

四个模型维度过滤条件仅作用于 `model_usage`。Run 与工具分析则依据当前内容读取权限、工作区 / Agent 范围以及 Run 的创建时间窗口筛选（模型回执状态 `failed` 不会用于筛选 Run 状态）。

### 响应 {#response}

`200` 返回 `{analysis: {...}}`：

| 字段 | 含义 |
| --- | --- |
| `from`, `to`, `as_of` | 实际生效的查询时间窗与读取开始时间 |
| `cost_unit` | 账户配置的计费单位，未配置时为 `null` |
| `workspace_public_id`, `agent_public_id` | 实际应用的资源过滤 UUID，未指定时为 `null` |
| `model_usage` | 模型回执汇总、状态计数、延迟分布与分组排行 |
| `execution` | Run 样本队列及其保留的工具调用统计 |

#### 模型用量 {#model-usage}

`model_usage.totals` 包含[工作用量报表的全部用量计数器](work-report.md)，并额外增加 `amount_sample_count`：即 `cost_amount` 非 `null` 的回执条数（包含真实的零金额回执）。已知金额统一以精确十进制字符串返回。`cost_complete` 延续既有的成本凭据完整性规则：未产生费用的失败回执即便金额样本数为零，其成本凭据也可以是完整的（`true`）——切勿用该布尔值反推是否实际观测到了费用发生。缺失的 token 字段不会累加任何已记录 token 数。

`status_counts` 包含 `succeeded`、`failed`、`discarded` 与 `abandoned`。每张回执代表一次实际启动的模型调用尝试，因此重试会分别独立计数；单次模型尝试失败并不等同于整次 Run 或用户目标失败。

`latency.duration_ms` 与 `latency.time_to_first_token_ms` 各自包含 `sample_count`、`missing_count`、`p50` 与 `p95`。每个指标各自剔除自身的 `null` 缺失样本（`0` 毫秒属于合法有效样本）。百分位数采用 PostgreSQL `percentile_disc` 计算最近秩（nearest-rank）真实观测整数毫秒值：无样本时两个百分位数均为 `null`；仅有一个样本时两者均等于该样本值。总耗时覆盖供应商派发网络 IO 全程；首字延迟（TTFT）仅在实际捕获到首个文本或推理增量分片时存在。

`breakdown` 包含 `group_by`、`rank_by`、`limit`、`total_group_count`、`groups: [{value, totals}]` 以及 `other`。每个分组的 `totals` 与剩余未上榜分组汇总的 `other` 均携带与窗口总计完全相同的计数器及金额样本数。分组先按指定排序指标降序排列，并列时按维度值升序排列。完整的目录模型引用（`catalog_model_ref`）包含所属供应商前缀，因此不同供应商下的同名底层模型不会被合并。按已知成本（`cost_amount`）排序时依据已知金额比对，同时如实保留成本凭据完整性标记；切勿将空集或全未知金额展示为已知的零成本。Top N 的 `limit` 仅裁剪输出行数，不会缩减底层数据库的全量聚合范围。

总计、状态计数、分组明细与精确百分位数全部在同一个数据库事务快照内计算完成。顶层百分位数覆盖过滤后的全量回执集合，而分组行仅携带计数器；如需查看某个具体分组的延迟百分位数，请将该分组维度值作为过滤参数重新发起查询（系统绝不使用历史分桶百分位数的二次平均值或分桶计数拼接来充当精确值）。

模型回执时间过滤使用回执落库时间 `recorded_at`，且仅纳入归属于当前可读、仍未删除会话的回执：永久保留的计费回执绝不会恢复已失去的内容访问权；不带会话归属的独立（standalone）回执不包含在内。指定 `agent_public_id` 过滤时会额外筛选回执消费者 UUID 为该 Agent 的记录；由人类成员直接提交的工作即便由某个 Agent 作答，其回执仍归属该人类成员。因此，本接口是面向可读内容的用量分析视图，而非个人账单。

#### Run 与工具分析 {#runs-and-tools}

`execution` 包含：

- `run_count`、`retained_run_count`、`details_pruned_run_count`；
- 对应 [Run 状态词表](../statuses.md)的 `status_counts`；
- `delivered_count`、`undelivered_count`、`completed_count`、`uncompleted_count`；
- 具有相同百分位数 / 样本数结构的 `latency.delivery_ms` 与 `latency.completion_ms`；
- 下述 `tools` 工具统计对象。

纳入统计的 Run 必须当前对调用方可读且创建时间落在 `[from,to)` 内。指定 Agent 过滤时，保留会话轮次已捕获的该回答方 Agent，或由该 Agent 创建的独立 Run。交付耗时（`delivery_ms`）度量 `delivered_at-created_at`；完成耗时（`completion_ms`）度量 `completed_at-created_at`（后台工作可能在主回复交付后继续运行）。所有耗时差值均在计算最近秩百分位数**之前**向下取整为整数毫秒；缺少任一时间戳端点的记录记为缺失样本（`missing_count`）。

`tools` 包含 `task_count`、`status_counts`、`error_result_count`、`latency`、`total_group_count`、`groups` 与 `other_task_count`。每个分组包含 `tool_name`、`task_count`、`status_counts`、`error_result_count` 与 `latency`。工具名按任务数降序、同名按存储工具名升序排列，受同一个 `limit` 上限裁剪；`other_task_count` 统计未进入前 N 分组的其余工具任务总数。

唯有该 Run 队列中尚未被清理回收的保留 `ToolTask` 行会纳入工具统计。每行仅代表其当前的执行代数（generation）：任务重试会清空上一代的时间戳、结果与认领者，因此此处统计的不是历史上每一次工具尝试的总和。工具状态计数采用[任务状态词表](../statuses.md)；`error_result_count` 单独统计状态为已完成但结果标记 `is_error: true` 的工具调用，与执行层本身的 `failed` 状态区分开来。工具耗时按 `completed_at-started_at` 向下取整至整数毫秒并按相同规则计算百分位数——该耗时包含派发排队等待、Run 暂停以及结果回传全程，并非纯粹的工具本地运行时间。并行工具的耗时绝不会累加计入外层 Run 耗时。

已超过保留期被清理的执行明细代表“证据已不可用”，而非“零次工具调用”；保留的 Run 级时钟与 `details_pruned_run_count` 仍按常规[执行明细保留期](execution-retention.md)规则正常展示。账户管理员、监护人与工作区所有者身份均不提供任何内容权限绕过特权。

### 状态码 {#status-codes}

| 状态码 | 含义 |
| --- | --- |
| `200` | 成功返回分析结果 |
| `400 parameter_missing` / `parameter_invalid` | 仅传了单边时间边界、时间戳格式错误、不支持的分组 / 排序维度，或非法的标量 `limit` |
| `400 window_invalid` | 起始时间不早于结束时间 |
| `400 window_too_wide` | 查询窗口超过 90 天上限 |
| `404` | 工作区无权访问或已删除，或指定的 UUID 不是 Agent |

浏览器控制台通过 `/usage` 页面展示同一分析视图，所有筛选条件直接编码在 URL 查询参数中。面向账户运维的全局模型统计另见独立的[管理员全局模型用量分析](../platform-api/admin-model-usage.md#read-an-analysis)。
