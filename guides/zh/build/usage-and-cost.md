# 用量与成本控制

每一次模型调用都会如实记录用量明细：各类别 token 计数、实际完成作答的模型与供应商，以及当该模型在账户计费单位下配置了价格时折算出的已知成本。用量记录是独立于预算结算之外的内核客观事实——应用层的任何后续操作都不会篡改已记录的模型调用账单。

## 在哪里读取用量 {#where-to-read-it}

| 统计维度 | 查看位置 |
| --- | --- |
| 单次 Run | Run 事件流上的 `usage` 事件；Run 与 Task 详情读取接口 |
| 单个会话 | 会话对象上的 `usage_summary`：汇总该会话下所有候选变体与后台调用的累计 token 数及已知成本。切换激活其他候选回答或撤销删除轮次绝不会扣减已发生的消费。 |
| 单次直接模型调用 | `InferenceRequest` 的返回结果 |
| 当前可读工作范围 | 控制台 **Overview** 展示归属于当前可读会话的周期用量；[工作用量报表](../reference/agent-api/work-report.md)与[工作用量与延迟分析](../reference/agent-api/work-analysis.md)（`GET /agent_api/v1/work_analysis`）提供编程式分类汇总及 p50/p95 延迟分位数 |
| 全账户汇总 | **Administration → Usage** 页面与 Platform API 的[管理员全局模型用量报表与分析](../reference/platform-api/admin-model-usage.md)（`GET /api/v1/admin/model_usage/analysis`）提供全账户汇总用量与延迟百分位数，不包含按成员行为或会话内容的下钻明细 |

汇总用量数据不受执行明细[保留策略](../operate/retention-usage-budgets.md)清理影响：即使旧轮次的执行明细已被裁剪，会话上的 `usage_summary` 仍完整保留累计总额。

## 成本估算机制 {#cost}

成本是根据模型可选配置的价格表（每百万 token 单价），按账户创建时一次性选定的计费单位计算出的估算值。未配置价格或价格无法解析的模型调用以不计金额（unmetered）方式正常放行：系统仍照常记录 token 用量，但货币金额字段保持缺省。显式完整配置为零单价的模型会产出精确的零成本记录。输入侧 token 预估在已预加载对应分词器（tokenizer）时按模型声明的分词器计算，仅作规划参考，不代表上游供应商最终账单的精确预测。

## 限制单会话成本 {#limit-one-conversations-cost}

当某个长周期运行的会话需要在累计已知成本达到指定小计时自动停止准入新的计费模型工作，可在该 Conversation 上设置 `cost_limit`。该限额使用账户统一的计费单位，并与会话现有的累计已知消费比对；它不统计派生子会话的消费，且分叉（fork）、侧边会话（Side）与 `spawn` 创建的子会话初始均默认不设上限。

当累计小计达到限额时，被拒的模型任务会报告 `conversation_cost_limit_reached`，并将其所属的 Run 挂起等待人工修复。恢复时请先读取当前会话，携带最新 `lock_version` 通过 `PATCH` 调高 `cost_limit` 或将其设为 `null`，然后显式对该失败任务发起 `retry`——此前已完成的工具调用、结果与原始执行上下文都会完整保留。仅调高限额本身不会自动重启工作；无任务图的纯文本直接回复在调整限额后使用重新生成（Regenerate）即可。浏览器控制台也提供完全一致的显式恢复步骤，详见[恢复会话成本上限挂起](../operate/recover-conversation-cost.md)。

已经获准发出的在途调用仍会正常完成，因此最终实际结算金额可能略微超出设定上限。明确免费的模型与未配置价格（unmetered）的工作仍遵循常规准入规则，未知价格的调用不计入金额小计。当返回 `cost_complete: false` 时，界面应将其展示为“不含部分未知成本的不完整小计”。关于精确数值格式、权限要求与准入判定细则请参阅[会话成本上限参考](../reference/agent-api/conversations.md#cost-limits)，任务级故障修复请参阅[错误处理与恢复](errors-and-recovery.md)。

## 提示词缓存（Prompt caching） {#prompt-caching}

Nexus 的多轮续跑链路围绕最大化复用供应商提示词缓存而设计：已声明的工具列表固定排在每一次缓存前缀的最前端（这也正是工具配置采用整包替换而非增量合并的原因），且后续轮次严格重放完全一致的历史消息前缀，使支持提示词缓存的模型供应商能够稳定命中缓存。缓存断点标记（cache markers）在请求编译阶段、完成模型专属提示词格式适配之后自动植入。
