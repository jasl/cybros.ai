# 会话已存推理历史（Stored conversation reasoning）

```text
GET /agent_api/v1/workspaces/{workspace}/conversations/{conversation}/turns/{turn}/variants/{variant}/reasoning
```

该端点用于读取单个候选回答（variant）保留的可展示推理文本。调用者须具备该会话的读取权限（包括通过分支 fork 访问继承轮次的情形）。被隐藏抹除（concealed）的会话、轮次或候选回答返回 `404`；与候选集（deck）接口一致，视图状态为 `hidden` 的轮次在已知精确标识时仍可通过此端点读取。不隶属于目标会话或目标轮次的标识返回 `404`。执行器传输平面凭据（executor transport credential）不可调用此成员平面端点。

```json
{
  "items": [
    {
      "task_key": "r2",
      "model": {"provider_id": "example", "model_ref": "reasoning-model"},
      "available": true,
      "text": "The provider's displayable reasoning text."
    }
  ],
  "pagination": {"next_before": null, "has_older": false}
}
```

对于由 Run 驱动的候选回答，返回列表中的每一项对应一个可见模型任务（含子委托分支任务）最终选定的模型调用。`model` 字段标识实际产出该段推理的那次模型调用（含实际生效的 `reasoning_enabled` 与设置时的 `reasoning_effort`），而非会话当前的默认模型。原生思考签名（signatures）、加密推理块、供应商原始请求/响应报文以及已被重试取代的旧调用尝试绝不会在此接口返回。若某次选定调用没有可展示的推理文本，则对应条目返回 `available: false` 且不含 `text` 字段。尚未启动的模型任务与内部隐藏（`hidden`）任务不会出现在列表中。无工具直接回复最多返回一条不带 `task_key` 的记录；手工编辑生成的候选回答无推理记录，返回空数组 `[]`。

默认首页按任务创建正序返回最新的 `20` 个选定模型任务。`limit` 取值范围为 `1`–`100`；非法的 `limit` 或游标返回 `400 parameter_invalid`。向前翻阅更早的任务时，将上一响应返回的不透明 `next_before` 原样作为 `before` 传入，客户端切勿自行解析游标结构。分页按模型任务总数计数（包含 `available: false` 的无推理文本任务），从而保证单页查询开销恒定有界，与会话整体历史长度无关。读取操作不获取任何业务写锁，也不驱动执行状态推进；新完成的模型任务会在重新请求首页时自然出现。该按需读取端点不会改变轻量级的时间线接口或实时文本流（transcript feed）载荷。

推理记录遵循[会话执行明细保留期](execution-retention.md)策略，而非会话正文的保留生命周期。一旦该候选回答的执行明细到期被回收清理，调用此端点将返回 `410 execution_details_pruned`（与“执行明细仍在但模型未产出可展示推理文本”严格区分）。事后调长保留期无法恢复已被清理的推理数据。

Ruby SDK 通过 `conversation.turns.reasoning(turn_id, variant_id, before: nil, limit: nil)` 暴露同一分页窗口。
