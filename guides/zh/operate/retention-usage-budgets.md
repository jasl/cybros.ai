# 保留策略、用量与成本

## 执行明细保留期 {#execution-detail-retention}

Nexus 会持久保留会话文本，并按期回收已完成的执行明细。账户默认的执行明细保留期为执行完成后 90 天。

保留的内容包括：轮次（Turn）与候选回答、原始提示词、最终回复正文、模型选择结果以及已落地的后续消息；分支（fork）引用继续有效，关键词搜索也继续可用。清理移除的内容包括：执行图（graph）、Task 输入与输出、工具结果正文、封存的供应商请求与响应载荷、推理轨迹（reasoning traces）、模型调用尝试记录以及归属于调用本身的输出文件。Run 仍保留其公开 UUID 与终态；会话的累计用量仍保留 token 统计与已知成本。

可在 **Administration → Retention** 下修改保留窗口，或使用命令行：

```sh
./cybros cmctl account retention        # 查看当前设置
./cybros cmctl account retention 180    # 保留执行明细 180 天
./cybros cmctl account retention off    # 关闭自动清理
```

自动清理要求后台作业服务处于运行状态。调大保留天数或关闭自动清理都无法恢复已被清理的明细；如需找回，请从备份恢复。事件流（event feed）保留其独立的 30 天重放窗口。独立 Run（standalone Run）与直接模型请求拥有各自的生命周期。

明细过期清理后，读取该 Run 的明细路由会返回 `410 execution_details_pruned`，对已过期回答发起重新生成（regenerate）会返回 `409`，但基于保留历史继续发送新输入仍可正常工作。详见[错误处理与恢复](../build/errors-and-recovery.md)。

## 用量统计 {#usage}

每次模型调用都会记录用量。会话的 `usage_summary` 会跨所有候选回答与后台调用累加 token 数与已知成本；切换激活候选或撤销某一轮次绝不会扣减已发生的消费记录。[工作总览（Overview）](work-console.md)展示归属于当前可读会话的周期用量。管理员可在 **Administration → Usage** 下查看全账户汇总用量，并按供应商、模型、工作负载（workload）和调用尝试状态筛选；该页面不提供按成员活动或对话内容的下钻明细。

成本是根据模型可选定价、按账户计费单位换算出的估算值。未配置定价的模型调用以不计费（unmetered）方式运行：系统照常记录用量数量，金额字段则保持缺省。

## 计费单位与会话成本上限 {#cost-unit}

账户计费单位仅配置一次——默认在创建首个所有者时设为 USD，也可在初始化表单的 **Advanced options** 中选择其他单位——此后不可更改。若模型定价使用了不同的货币单位，系统会将成本记为未知，而不会做汇率折算；模型调用本身不受是否设置计费单位影响。

成员可以为自己控制的会话设置[单会话成本上限](../build/usage-and-cost.md#limit-one-conversations-cost)。该上限仅依据该 Conversation 自身的已知累计小计判定，不会向管理员授予会话正文读取权或执行控制权；恢复流程详见[恢复会话成本上限挂起](recover-conversation-cost.md)。相关 API 详见[管理员：保留期设置](../reference/platform-api/retention.md)、[管理员：模型与供应商](../reference/platform-api/admin-models.md)与[管理员：全局模型用量](../reference/platform-api/admin-model-usage.md)。
