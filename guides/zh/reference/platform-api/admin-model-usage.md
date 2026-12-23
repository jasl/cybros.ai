# Platform API v1：管理员模型用量报表

这份只读报表基于持久化的用量回执聚合全账户的模型调用统计。

## 路由 {#routes}

```http
GET /api/v1/admin/model_usage/report
GET /api/v1/admin/model_usage/analysis
```

## 读取用量报表 {#read-a-report}

### 端点 {#endpoint}

```http
GET /api/v1/admin/model_usage/report
```

### 认证 {#authentication}

要求活跃的人类 `owner` 或管理员出示 API Session 或 `platform` 平面访问令牌；同时适用 [Platform API 的安全 Cookie 只读规则](../platform-api.md#authentication)。

### 请求 {#request}

查询参数：

- `from`、`to` — 必填 ISO8601 时间点，构成左闭右开区间 `[from, to)`，且两端都必须对齐到所选时间粒度（`unit`）的 UTC 整点边界。
- `unit` — 时间粒度，可取 `hour`（默认）、`day` 或 `month`。
- 单次查询窗口最多可包含 1,000 个时间序列数据点。如需查询更长时间跨度，请改用更大的 `unit` 粒度，或拆分为多个相邻且边界对齐的子窗口。
- 可选精确匹配维度过滤参数：`provider_id`、`catalog_model_ref`、`workload`、`status`。不支持按成员、付款方、Workspace 或计费主体（`billing_subject`）过滤；本报表不提供任何成员活动明细或会话内容下钻。

### 响应 {#response}

```json
{
  "report": {
    "unit": "hour",
    "series": [
      { "bucket_start_at": "2026-08-21T10:00:00Z", "request_count": 3,
        "input_tokens": 900, "cache_read_tokens": 0,
        "cache_creation_tokens": 0, "output_tokens": 120,
        "reasoning_tokens": 0, "total_tokens": 1020,
        "cost_amount": "0.0405", "cost_complete": true }
    ],
    "totals": { "request_count": 3, "...": "same members" }
  }
}
```

时间序列会对窗口内的每个单位时间桶补零填充——没有任何调用的空闲小时也会输出全零数据点，而不会出现时间空洞。`cost_complete` 是聚合层面的完整性标记：代表计入统计的每一张应计费回执都具备已知的货币金额（不产生费用的失败调用按空真条件视为完整；任何一笔未计价的成功调用都会使该标记保持为 `false`，与单张回执自身的公开语义完全一致）。

报表在同一数据库快照下将已持久化的预聚合汇总（rollups）与尚未汇总的最新用量无缝合并，精确覆盖所请求的对齐时间窗口。执行明细过期清理不会删除用量回执。

### 状态码 {#status-codes}

`200` 返回用量报表。未对齐边界或超出点数上限的时间窗口返回 `400`（`window_invalid`、`window_too_wide` 或 `unit_unsupported`），绝不会静默截断所请求的时间范围。除窗口参数外的每一个查询键都会被视为过滤条件：未知键名返回 `filter_unsupported`，非标量过滤值返回 `filter_invalid`，绝不会静默忽略过滤条件而放大为全账户查询。

浏览器端报表入口位于 **Administration → Usage**。成员视角的工作台统计请参阅[查看并恢复运行工作](../../operate/work-console.md)。

## 读取多维分析 {#read-an-analysis}

```http
GET /api/v1/admin/model_usage/analysis
```

这项独立查询在汇总基础上提供按维度分组、Top N 排名以及精确的延迟分位数统计。它采用与上方报表完全一致的人类管理员认证规则，直接读取永久保留的 Account 用量回执，并包含独立 Run（standalone work）产生的调用，但绝不暴露任何成员、Workspace、回执 ID、Run、工具名称或业务内容链接。

查询接受 `from`、`to`、`group_by`、`rank_by`、`limit`，以及四个精确匹配过滤参数 `provider_id`、`catalog_model_ref`、`workload`、`status`。`from` 与 `to` 必须同时传入或同时省略：省略时默认选取最近 7 个完整的 UTC 自然日；不带时区偏移的时间值按 UTC 解析。精确的左闭右开窗口跨度最长不超过 90 天，不做自动取整或截断。本接口不设 `unit` 参数，也不返回时间序列。响应中的 `from` 与 `to` 以保留 6 位小数精度的 UTC ISO8601 时间戳原样呈现数据库实际查询窗口，`as_of` 则保留常规时间戳编码精度。

`group_by` 取上述四个维度之一，默认为 `provider_id`。`rank_by` 可取 `request_count`（默认）、`total_tokens` 或 `cost_amount`。`limit` 默认为 10，取值范围 1–50。空白过滤值代表不过滤（匹配全部）。传入未知查询键（包括成员、付款方、Agent、Workspace 及计费主体选择器）返回 `400 filter_unsupported`；传入非标量的维度值返回 `400 parameter_invalid`。非法的分组/排序字段或非法的 `limit` 标量同样返回 `400 parameter_invalid`；起止顺序颠倒或非法的窗口返回 `400 window_invalid`，超过 90 天跨度的窗口返回 `400 window_too_wide`。这些拒绝响应绝不会静默放宽或截断调用方请求的分析范围。

`200` 返回 `{analysis: {from, to, as_of, cost_unit, model_usage}}`。其中 `model_usage` 包含 `totals`、`status_counts`、`latency` 与 `breakdown`，严格复用[工作分析中的模型用量结构](../agent-api/work-analysis.md#model-usage)，但不包含 `execution`、`workspace_public_id` 或 `agent_public_id`。

`totals` 及每个分组的计数器中均单独包含 `amount_sample_count`，与 `cost_complete` 相互独立：一次不产生费用的失败尝试在现有完备性规则下虽满足 `cost_complete`，但并不计入金额样本；而真实的零金额计费则计为一个有效金额样本。货币金额始终为精确十进制字符串。Top N 截断不会影响全窗口 `totals` 总计；排在 Top N 之外的所有剩余分组会归入 `other` 汇总行，并根据这些剩余分组自身的计数器独立推导 `cost_complete`。按已知成本排序时，绝不会将成本未知的记录当作零成本处理。

回执归属时间以 `recorded_at` 为准，而非 Run 创建时间或模型调用开始时间。`duration_ms` 与 `time_to_first_token_ms` 各自拥有独立的样本数与缺失数计数，以及基于最近秩（nearest-rank）计算的 `p50`/`p95` 整数毫秒分位数：零毫秒属于有效样本，无样本时分位数为 `null`，仅有单个样本时两个分位数均取该样本值。首字延迟（TTFT）要求实际捕获到了文本或推理增量事件。所有返回部分均读取同一数据库快照；各分组行携带计数器，若需查看特定分组的延迟分位数，将该分组设为过滤条件即可精确获取——系统绝不对预聚合分桶的分位数做二次平均。

浏览器端入口为 `/admin/model_usage`，展示固定的最近 7 天摘要并提供独立的聚合数据导出下载。交互式自定义多维分析可通过本 API 调用，详见[导出保留数据与诊断包](../../operate/export-data.md)。
