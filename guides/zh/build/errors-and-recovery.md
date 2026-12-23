# 错误处理与恢复

故障可能出现在三个不同层级：单次 HTTP 请求、Run 内部的某个任务（Task），或者整个 Run / 会话。不同层级的故障在各自对应的位置暴露，恢复手段也各不相同。

| 故障层级 | 查看位置 |
| --- | --- |
| API 请求失败 | HTTP 状态码与顶层 `error` 错误信封 |
| 单个任务（Task）失败 | Run 的任务详情：`status` 与 `error: { key, detail? }`，以及 `task_status` 事件 |
| Run 挂起 | Run 的 `status` 与 `attention: { reason, blocked_task_keys }`，以及 `attention_required` 事件 |
| 候选回答终止 | 轮次下候选变体（variant）的状态；处于 `failed` 或 `canceled` 的候选回答已进入终态，不是有效答案 |

## HTTP 请求错误 {#request-errors}

两个 API 家族中由控制器处理的错误均采用统一的 JSON 错误信封：

```json
{ "error": { "code": "unauthorized", "message": "Unauthorized" } }
```

| 状态码 | 错误码（`code`） | 原因 | 处理方式 |
| --- | --- | --- | --- |
| `400` | `bad_request`、`parameter_missing`、`parameter_invalid` | JSON 格式非法、缺少必填根键，或标量参数格式错误、非正数、超出上限 | 修正请求参数；服务端绝不会静默截断（clamp）越界值 |
| `401` | `unauthorized` | 凭据缺失、过期、已吊销、被权限围栏拦截或发错了权限平面——外部表现刻意不可区分 | 提供对应平面上有效的凭据，或重新建立连接 |
| `403` | `not_authorized`、`administrator_required`、`user_not_administrable` | 明确因身份权限不足被拒：只读（`read`）成员尝试写入、非管理员访问管理路由，或操作调用方无权管理的目标 | 切换为具备所需权限的主体执行操作 |
| `404` | `not_found` | 作用域查找未命中；无权访问的记录与已删除（墓碑）记录表现完全一致 | 检查资源 ID 与当前主体的访问权限 |
| `409` | `stale_object`、`already_claimed`、`not_addressed_here`、`task_not_claimable`、`execution_in_progress`、`cost_unit_conflict`、`idempotency_envelope_mismatch` 等 | 当前操作与服务端最新状态冲突 | 先重新读取最新状态再做判断；切勿盲目原样重试 |
| `410` | `execution_details_pruned` | 执行明细已因超出保留期被清理 | 直接读取保留的正文文本；请提交新输入继续对话，而不要对已过期候选执行重新生成 |
| `422` | `validation_failed`、`invalid_steps`、`schedule_finished`、`unknown_result_upload` 等 | JSON 语法合法，但违反资源的业务校验规则 | 根据错误消息指出的字段修正请求内容 |
| `429` | `rate_limited` | 当前资源的速率配额已耗尽 | 严格遵守 `Retry-After` 响应头（整数秒）退避 |
| `5xx` | — | 未捕获的应用异常或上游故障；响应体可能是 JSON、非 JSON 或为空 | 按状态码归类；在重发写操作前，先通过读取回查或原幂等键确认前次请求是否已落库 |

网络连接中断或收到 `5xx` 并不证明写请求未被执行。凡是支持 `Idempotency-Key` 的资源，恢复时请携带完全相同的幂等键与请求体重新发送：工作区、会话、分支（fork）、输入与键值存储（store entry）的创建接口均会原样重放最初的状态码与响应体，并附带 `Idempotency-Replayed: true`。

## 任务级失败 {#task-failures}

任务（Task）共有以下状态：`waiting | needs_approval | running | dispatched | awaiting_input | completed | failed | canceled | timed_out | uncertain | skipped`。早于新增状态发布的旧版客户端应将不认识的状态视为仍在运行中（live）。失败的任务会携带 `error.key`：

| `error.key` | 原因 | 恢复方式 |
| --- | --- | --- |
| `approval_denied` | 命中 `deny` 规则，或在 `rules` 模式下未命中任何 `allow` 规则 | 作为工具错误数据交由模型读取；如需放行可在后续轮次调整审批规则 |
| `approval_expired`（`timed_out`） | 挂起待审超过 24 小时无人批准 | 下一轮模型会读到超时结果；下次请在有效期内完成审批 |
| `tool_failed`、`tool_timeout`、`tool_uncertain` | 工具执行报错、超出截止时间，或执行器租约过期且未提交结果 | `uncertain` 表示外部副作用可能已经发生；需由人工检查后通过 `retry` 或 `abandon` 拍板 |
| `tool_not_served`、`executor_revoked` | 没有符合资格的执行器提供该工具，或目标执行器已被移除 | 选择有资格的 Runner 或重新连接对应执行器 |
| `provider_http_error`、`provider_error`、`provider_overloaded`、`provider_transient_exhausted`、`attempt_budget_spent` | 模型供应商报错或当前路由重试预算耗尽 | 仅经归类的可重试故障耗尽时才会推进至已捕获的下一回退候选；异常生成中断仍视为终态失败 |
| `provider_model_unavailable` | 模型供应商返回 HTTP 401、403 或 404 | 修复供应商凭据、启用状态或模型引用配置 |
| `provider_context_overflow`、`context_overflow` | 请求体积超出模型上下文窗口 | 自动触发上下文压缩（compaction）修复，而非简单原样重试 |
| `model_refused` | 安全分类器拒答或内容合规拦截 | 分类器拒答可按权限约束推进至已捕获的下一候选模型；内容封禁则不能自动切换 |
| `conversation_cost_limit_reached` | 在计费任务准入前，会话累计已知成本已达到单会话上限 | 调高或清除会话成本上限，然后显式重试该失败任务 |
| `model_capability_unavailable` | 所选模型缺少本次请求所需的能力（如不支持工具调用） | 改选支持该能力的模型 |
| `await_failed`、`await_timeout` | 挂起的人工提问或 `wait` 失败/超时过期 | 对挂起状态做出人工裁决 |
| `missing_input`、`round_expansion_refused`、`input_source_unavailable` | 步骤缺少可发送的输入，或其生成的调用无法合法编排 | 检查错误详情并编写修复操作 |
| `run_canceled` | 任务尚未启动即被会话/Run 停止操作取消 | — |

模型自动恢复依赖有界的单供应商重试次数与已捕获的 `fallback_models` 列表；单个编排步骤无法自行扩充重试预算。显式调用任务级 `retry` 会在所选模型（包括此前拒答或耗尽预算的同一模型）上创建一次全新的有界调用；它会保留此前的调用历史，因此已消耗过的自动回退路由不会重新复活，后续修改个人 profile 配置也不会篡改已捕获的回退链。详见[模型选择与故障恢复](../reference/agent-api/models.md#model-selection-and-recovery)。

普通步骤失败遵循三种失败策略：`propagate`（跳过尚未启动的下游依赖节点）、`absorb`（就地结案并将错误交还下游读取）或 `halt`（挂起整个 Run 等待修复）。模型任务因触及单会话成本上限被拒时，在保留原声明策略的同时，实际生效行为固定按 `halt` 处理。

可执行 `retry` 或 `abandon` 的候选任务必须满足：状态为 `failed`、`timed_out` 或 `uncertain`，且尚无 `failure_resolution`；其中显式编排为 `absorb` 的失败任务除外（唯一例外是 `error.key: conversation_cost_limit_reached` 的 `model_task`）。已结案的竞速组败出分支（race loser）同样不可重试；该边界规则详见[失败策略](../reference/agent-api/run-statuses.md#failure-policies)。注意 Run 的 `attention.blocked_task_keys` 中还可能包含待答提问（`ask`）与待审批项，因此不能直接把它等同于可重试任务列表。

## Run 挂起与人工恢复 {#run-holds}

Run 共有以下状态：`pending | running | paused | needs_attention | canceling | completed | canceled`。Run 没有单独的 `failed` 状态——携带明确原因的 `canceled` 即代表 Run 失败终止。

处于 `needs_attention` 的 Run 会标明挂起原因——`halt_failure`、`awaiting_human` 或 `deliverable_unresolved`——以及阻塞它的任务键列表。**挂起等待（hold）没有倒计时上限**：它会一直稳妥保留，直到人工做出决定。可用的恢复动词包括：`retry`（在原任务谱系下重新运行该失败任务，可按需改选其他模型）、`abandon`（将该失败标记为已放弃结案，让 Run 跨过它继续推进）以及 `compact`（追加摘要任务修复超窗的模型轮次）。修复指令生效后，Run 会回到 `running` 状态；若后续仍有无法解开的阻塞，Run 会再次进入 `needs_attention`。显式 `retry` 仅重跑失败的那一个节点，已完成的工具调用与子会话请求均完整保留。对整轮回复执行重新生成（regeneration）是推倒重来的另一项独立操作，不应将其当作保留已完成工作成果的故障恢复手段。

## 常见故障恢复规程 {#recovery-procedures}

**瞬态故障**（限流、过载、网络超时）：严格遵守 `Retry-After`、限制最大重试次数，并在重发写操作前先查询资源状态——看似失败的一轮对话可能已经修改了工作目录文件或调用了外部工具。

**流式连接断开**：连接断开本身不证实任何成功或失败。请重新连接、从本地保存的游标排空事件重放，并通过 HTTP 读取轮次或任务的权威状态；详见[持久事件与实时流](events-and-streaming.md)。

**被拒绝的会话输入**：状态为 `blocked` 并带有 `blocked_reason`。请直接编辑修正或删除该输入，切勿重复提交新输入。

**触及单会话成本上限**：失败的模型任务及其下游等待节点会被一并挂起。请先读取会话，携带当前 `lock_version` 调高或清空 `cost_limit`，再显式对该失败任务发起 `retry`；已完成的工具与结果均完好保留。不走任务图的纯文本直接回复没有可重试的任务节点：调整限额后读取其 `turn_status` 失败原因并执行重新生成（Regenerate）即可。仅修改限额本身不会自动重启已挂起的工作，且已被 Stop 终止的执行保持终态不变。详见[用量与成本控制](usage-and-cost.md#limit-one-conversations-cost)。

**执行明细已过保留期**（`410 execution_details_pruned`）：历史最终文本与终态仍然保留，向该会话继续发送新输入不受影响；但尝试对已清理明细的旧候选回答执行重新生成会返回 `409`。

**凭据异常**：`401` 永远不会解释具体原因。若 OAuth 刷新轮换期间因网络异常导致结果不明，请将该连接视为已失效并重新发起设备码授权，切勿重放旧的 refresh token。
