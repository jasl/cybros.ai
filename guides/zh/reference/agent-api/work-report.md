# Agent API v1：工作用量报表（Work report）

成员平面的工作用量报表汇总调用方当前可读的工作统计与时间序列。该接口遵循[通用鉴权与错误契约](../agent-api.md)。账户管理员身份不会额外授予任何内容访问权。

## 路由 {#routes}

```http
GET /agent_api/v1/work_report
```

## 读取工作报表 {#read-a-work-report}

### 端点 {#endpoint}

```http
GET /agent_api/v1/work_report
```

### 请求 {#request}

| 查询参数 | 含义 |
| --- | --- |
| `workspace_public_id` | 可选的可访问工作区 UUID；省略时横跨调用方所有可访问的工作区 |
| `agent_public_id` | 可选的 Agent UUID；筛选关联的 Run 及归属该 Agent 消费的用量 |
| `from`, `to` | 定义左闭右开时间窗 `[from, to)` 的 ISO 8601 时间戳 |
| `unit` | 时间分桶粒度：`hour` 或 `day`；默认为 `day` |

必须同时提供起止边界或同时省略；省略时自动选用最近 7 个完整的 UTC 自然日。起止边界均须对齐到所选 UTC 分桶粒度的整边界。单份报表最多包含 1,000 个时间桶；参数非法或窗口过宽的请求会直接拒绝，绝不静默截断。

### 响应 {#response}

`200` 返回 `{report: {...}}`，包含以下字段：

| 字段 | 含义 |
| --- | --- |
| `from`, `to`, `unit` | 实际生效的时间窗与分桶粒度 |
| `as_of` | 本次报表读取开始的时间戳 |
| `workspace_public_id` | 实际应用的工作区 UUID，未限定时为 `null` |
| `agent_public_id` | 实际应用的 Agent UUID，未限定时为 `null` |
| `current.run_counts` | 当前处于每种 Run 状态的实时数量 |
| `current.attention_count` | 当前存在生效关注原因的可读 Run 数量 |
| `totals` | 所选时间窗内的汇总度量 |
| `series` | 按时间桶排列的度量数组，每项携带 `bucket_start_at` |
| `previous` | 紧邻前一个等长时间窗口的 `from`、`to` 与 `totals` 汇总 |

`current` 反映当下实时状态，不受历史查询时间窗限制；状态键包含 `pending`、`running`、`paused`、`needs_attention`、`canceling`、`completed` 与 `canceled`。

`totals` 与每个 `series` 分桶度量对象均包含 `created_runs`、`active_answering_agents` 与 `conversation_usage`：

- `created_runs` 按创建时间统计 Run 数量。
- `active_answering_agents` 统计该时间段内创建的会话轮次 Run 上所捕获的不重复回答方 Agent 数量。注意整段周期的去重总数不一定等于各分桶去重数之和；独立 Run 的创建者以及单纯保持在线的执行器连接均不计入该指标。
- `conversation_usage` 包含 `request_count`、`input_tokens`、`cache_read_tokens`、`cache_creation_tokens`、`output_tokens`、`reasoning_tokens`、`total_tokens`、`cost_amount` 与 `cost_complete`。它按回执产生时间统计归属于当前可读会话的已记录模型调用尝试（含重试）；不带会话归属的独立（standalone）模型用量排除在外。无活动的时间桶填充零值；缺失的 token 字段不累加计数，汇总值不代表所有请求均有完整 token 上报。`cost_amount` 为以账户计费单位表示的已知金额十进制字符串；`cost_complete: false` 表示存在未定价回执，当前金额仅为不完整小计。

传入 `agent_public_id` 过滤时，Run 统计保留会话 Turn 捕获了该回答方 Agent 的会话 Run 以及由该 Agent 创建的独立 Run；用量统计还额外要求回执消费者 UUID 为该 Agent。由人类成员直接提交的工作即便由所选 Agent 作答，其用量仍归属于该人类成员。该过滤参数不会授予调用方可读会话与 Run 范围之外的额外访问权。

无论是实时计数还是历史序列，可见性均在读取当下实时核验：访问权限调整、记录删除与保留期清理都会改变可见的历史统计结果。用量回执在执行明细清理回收后依然保留。读取这些统计指标不会改变任何预算额度或账单结算。面向全账户的管理员全局用量报表另见[管理员：全局模型用量](../platform-api/admin-model-usage.md)。

### 状态码 {#status-codes}

| 状态码 | 含义 |
| --- | --- |
| `200` | 成功返回报表 |
| `400 parameter_invalid` | 仅提供了单边时间参数或时间格式错误 |
| `400 window_invalid` | 起止时间顺序颠倒或未对齐所选时间粒度 |
| `400 window_too_wide` | 时间分桶数超过 1,000 上限 |
| `400 unit_unsupported` | 不支持的分桶粒度 |
| `404` | 所选工作区无权访问或已删除，或指定的 Agent UUID 不对应任何 Agent |

浏览器工作台概览与下钻视图见[查看并恢复运行工作](../../operate/work-console.md)。

如需按模型维度分组、查看 Top N 排行、精确延迟百分位数以及保留的工具调用耗时分析，请使用独立的[工作用量与延迟分析](work-analysis.md)接口。
