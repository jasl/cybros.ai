---
title: "Run 状态与失败策略"
description: "每个任务状态的含义、三种失败策略与待处理挂起、所有类型化错误键，以及 Run 状态与请求信封上限。"
---

# Run 状态与失败策略

任务当前所处的位置、正在等待哪一方、任务失败时会发生什么，以及客户端如何读取状态并执行修复。用于解除挂起的裁决动作——`retry`、`abandon`、`approve`、`deny`、`cancel`——详见[运行（Runs）](runs.md)。

## 任务状态 {#task-statuses}

任务状态枚举：`waiting | needs_approval | running | dispatched | awaiting_input | completed | failed | canceled | timed_out | uncertain | skipped`。

## 状态所指代的等待方 {#what-a-status-names}

任务的 `status` 指明当前正在等待**谁**，而任务的 `kind` 指明这项等待是**什么**；两者正交独立，互不推导。

- `waiting` 表示正在等待前置依赖（调度引擎内部称之为 `queued`）。
- `needs_approval` 表示正在等待审批人：审批阶段仅为工具调用所独有——因为唯有工具调用的副作用会触及用户自己的文件系统与 Shell；模型轮次由准入平面把关，不设审批阶段。在 `bypass` 模式下，审批阶段在单个事务内直接跨越并放行，静态查询绝不会观测到该中间态；在 `ask` 或 `rules` 模式下，规则未能自动决断的模型工具调用会停留在 `needs_approval`，投递至宿主的 Agent 地址，以 `approval` 类型列在其收件箱中，同时在所属 Turn 保持 `running` 的前提下向 Run 发出 `approval_required` 关注原因，直至由 `approve`、`deny`、24 小时挂起时钟超时（按该任务自身的 `on_failure` 结算为 `timed_out` 且错误键为 `approval_expired`）或停止操作结束（随其余未启动工作一并取消，`error.key: run_canceled`）。
- `running` 表示内核自身正在执行——例如驱动供应商请求的模型轮次，或在内核自有后台作业中运行的内核工具。
- `dispatched` 表示任务已交由内核之外持有凭据证明的一方处理：例如已向 Runner 宣告派发的工具调用，或 `resolution_token` 已随追加入口回执发出的客户端编写 `await`。
- `awaiting_input` 表示正在等待一位并未获发专用令牌的人类成员：即模型通过任务子操作或 `ask` 工具发起的无令牌等待。
- `uncertain` 是超时清扫器针对“已被认领、不可安全重放且执行器到期仍未交回结果”的工具调用所标记的状态：其外部副作用可能已经发生，因此系统绝不会盲目重跑，而是交由人类成员通过 `retry` 或 `abandon` 做出裁决（见[执行器收件箱](executor-inbox.md)中的过期章节）。

每种任务类型各自声明其合法的状态机，因此上述列表是所有类型的并集而非通用菜单——例如屏障节点（join）绝不会处于 `running`；任何早于新版本发布的客户端若遇到未知的任务状态值，都必须将其视作仍在运行中（live）而非已终结。

## 失败策略 {#failure-policies}

对于常规失败：

- `propagate` 会递归跳过其所有尚未启动的后代节点；汇聚屏障（join）会将被跳过的上游视作已结算的非成功分支。
- `absorb` 会直接满足下游依赖，并在写入失败的同一事务中将失败标记为已解决。
- `halt` 是人工裁决挂起策略：Run 会先把其余仍可继续运行的分支跑完，待进入静默收敛态（quiescence）且仍存在未解决的失败时，Run 转为 `needs_attention`（`attention.reason: halt_failure`），直至有人做出裁决——且**该挂起不设倒计时**，Run 会一直停在原处等待人工决定。

可用的裁决动作包括 `retry`（在同一任务谱系下重新运行失败任务）、`abandon`（将该失败标记为已放弃解决，使 Run 越过它继续推进）以及 `compact`（为超限模型轮次追加摘要修复任务）。客户端应按内核自身的统一规则从执行轨迹（trace）计算可裁决候选——即满足 `status ∈ {failed, timed_out, uncertain}`、无 `failure_resolution` 且实际生效失败策略非 `absorb` 的任务（`absorb` 失败在发生瞬间即已自动解决，两个裁决接口均不接受它）——而不应仅依赖有界的 `attention.blocked_task_keys`，唯一需要纳入考量的边界例外见屏障章节：若某个 `halt` 败北分支的所有下游消费者都已是结算完毕的 `any | quorum` 竞速屏障或因该竞速被取消的任务（`join_loser_canceled`），该失败会被自动吸收，绝不会成为待裁决候选。因此，已被取消分支中更早发生的失败绝不会在竞速得出答案之后反过来挂起整个 Run；但仍有未完成下游消费者的 `run_out` 分支依然遵循其自身声明的失败策略。

裁决者随后可执行重试、放弃，或追加修复步骤——成功追加步骤会将挂起中的 Run 释放回 `running`（由调度器检验修复效果；若剩余图仍无法推进，Run 会再次进入挂起）。如果整张任务图虽已全部解决，但最终交付目标（deliverable）未能成功完成，Run 会以 `deliverable_unresolved` 挂起——内核绝不会凭空编造最终答案。**该挂起同样不设倒计时：**挂起状态会一直保持到人类回应为止——所有成熟参考实现在此均无限期静置等待，用户离开去吃顿晚饭，回来时绝不能面对一个原本点一下重试就能救活却被系统擅自判死的 Run。长期废弃清理归属保留期与软删除（tombstone）机制，绝不由超时清扫器代劳。

`model_task` 上的 `conversation_cost_limit_reached` 属于可修复的控制类失败，其实际生效策略固定为 `halt`（哪怕编写时声明为 `absorb` 或 `propagate`）。任务上的 `on_failure` 字段仍原样报告编写时声明的策略值；下游依赖保持等待，显式人工裁决与已结算竞速败北分支吸收规则仍保持更高优先级。调高或清除[会话成本上限](conversations.md#cost-limits)后重试该被拒任务即可；仅修改上限配置本身不会自动重启该任务。

## 模型的提问 {#a-model-s-question}

模型发起的提问在 Run 处于 `running` 时以 `awaiting_human` 对外宣告：任务本身停在 `awaiting_input`，而 Run **保持 `running`**，表明持有待答提问的 Run 并未进入静默停滞，关注原因字段则让外界得以区分“正在等人类回答”与“正在后台忙碌计算”。（`awaiting_human` 是 Run 级的关注原因；`awaiting_input` 是 Task 级的状态——两个维度，有意采用两个不同词。）

只有无人持有专用令牌的提问才会触发此宣告——由**客户端手工编写**的 `ask` 在创建回执中已经拿到了 `resolution_token`，说明调用方早已安排好应答流程，若再发关注广播反而会拿调用方特意设计的同步会合点去打扰运维人员。因此，`attention_required` 事件的 `blocked_task_keys` 在 `awaiting_human` 下点名待答提问任务，在 `halt_failure` 下点名待裁决失败任务；已确立的关注标记绝不会被后来者覆盖，因此 `halt_failure` 的优先级高于 `awaiting_human`。

## 错误键 {#error-keys}

失败任务携带 `error: {key, detail?}`。

| 错误键 | 含义 |
| --- | --- |
| `provider_http_error` | 供应商返回了 HTTP 错误状态码 |
| `provider_model_unavailable` | 供应商返回 HTTP 401、403 或 404 |
| `provider_context_overflow` | 供应商因上下文长度超限拒绝了请求 |
| `context_overflow` | 组装后的请求超出存储字节上限，供客户端压缩逻辑消费的信号 |
| `missing_input` | 任务没有可发送的提问内容，包括拼接后最后一条消息仍是助手自身发言的情形 |
| `input_source_unavailable` | 任务声明读取的上游来源已不可用 |
| `round_expansion_refused` | 模型的工具调用无法展开为工具扇出（例如陷入重复调用死循环），轮次直接失败而不会凭空消失 |
| `provider_error` | 供应商完成了交互但上报异常生成结束（`finish_quality: error`） |
| `model_refused` | 供应商拒绝完成该步骤，详见下文 |
| `provider_overloaded` | 步骤预算内的每一次尝试均遇到供应商过载，详见下文 |
| `provider_transient_exhausted` | 可重试的传输、流式或服务端故障耗尽了当前路由的重试预算 |
| `attempt_budget_spent` | 尝试预算耗尽，且不满足任何自动恢复分类条件 |
| `conversation_cost_limit_reached` | 在允许有定价调用尝试准入前，会话已知累计成本已达到上限 |
| `model_capability_unavailable` | 模型不支持请求所需的能力——例如在不支持 `tool_calls` 的模型通道上声明了工具 |
| `tool_failed`, `tool_timeout`, `tool_uncertain` | 挂起工具调用的三类终态错误 |
| `await_failed`, `await_timeout` | 挂起等待任务的两类终态错误 |
| `executor_revoked` | 尚未认领的工具调用所指向的执行器先行被移除——按任务自身的 `on_failure` 记为 `failed`，与 `tool_not_served` 一致 |
| `run_canceled` | 停止操作（Stop）在任务启动前将其取消时统一写入的错误键 |

`provider_context_overflow` 会优先武装上下文压缩修复而非普通重试；唯有当该轮次此前已经修复过一次、或根本没有前置历史可供摘要时，才会作为失败暴露给客户端。

发生 `provider_error` 时，该步骤直接失败，供应商已上报的用量照常计费，而已流出的部分文本、推理内容与工具调用全部丢弃：不会展开工具轮次、不会消耗自动重试，也不会触发已声明的回退模型。错误详情会标明供应商返回的结束原因词。

### model_refused {#model-refused}

供应商拒绝了该步骤：其安全分类器拒绝了请求或回答（`finish_quality: refused`），或内容保护机制拦截了输出（`blocked`）。底层调用已完成并照常计费，但该步骤没有可用回答。

分类器拒绝（`refused`）可将步骤重新入队至已捕获 `fallback_models` 中的下一个合资格路由：任务状态回到 `waiting`，其 `result.model_change` 记录被替换的原路由、`reason: model_refused` 以及供应商返回的分类（若有）。内容保护拦截（`blocked`）不允许自动切换模型。若未配置回退链、回退链已耗尽或受约束禁止切换，则保留失败状态。

该轮次保留供应商的拒绝凭据与已计费用量。当没有任何候选模型能够作答时，任务的 `error.detail` 描述最终结果。已执行完成的工具不会重跑。显式任务重试可以在同一模型上发起一次全新的有界调用，也可以在已捕获约束允许的范围内指定替换模型，同时保留已消耗的自动回退历史。

### provider_overloaded {#provider-overloaded}

在该步骤预算所消耗的**每一次**尝试中，供应商均返回过载——即 HTTP 503、HTTP 529，或 Anthropic 流式返回的 `overloaded_error`。若多次尝试中夹杂了任何其他瞬态错误而耗尽预算，则归类为 `provider_transient_exhausted`；速率限制（HTTP 429）绝不算作过载，系统会等待通道的 `Retry-After` 冷却下限并在预算内重试。

当当前路由的有界尝试次数耗尽后，该失败可推进至下一个获准使用的已捕获回退模型，`model_change` 记录 `reason: provider_overloaded`。混合型可重试传输/服务端故障耗尽则使用 `provider_transient_exhausted`。结果回执邮件不会额外切换到接收方当前的默认模型。手动任务重试会创建一次全新的有界调用，但不会重置补充此前已消耗的自动回退路由。

有关可用性跳过、模型/供应商约束、同模型身份判定与整链预算上限的完整规则，请参阅[模型选择与恢复](models.md#model-selection-and-recovery)。

发生自动切换的模型步骤在本轮剩余延续中会继续留在回退模型上，但它新启动的子工作——编排步骤成员、`delegate_task` 分支，以及 `spawn` 或 `request` 默认携带的模型——仍从该谱系最初配置的模型起步。

## Run 状态 {#run-statuses}

Run 的状态枚举为 `pending | running | paused | needs_attention | canceling | completed | canceled`。Run 本身没有 `failed` 状态：带失败原因的取消即代表 Run 失败，而外层轮次形态（turn shape）中的 `failed` 是从 `needs_attention` 挂起或带原因取消派生出来的。

## 信封上限 {#envelope-caps}

单次请求最多 64 个步骤；每个并行扇出（fan）及后续步骤的等待列表最多 32 个成员（超出返回 `too_wide_a_fan`）；每个模型步骤最多读取 33 个结果源（超出返回 `too_many_reads`）；请求体上限为 1 MiB。这些均属于单次请求卫生上限，而非整次 Run 的累计上限：系统有意不设单次 Run 的总规模硬上限，并发容量统一由准入平面管控。

单条存储消息体的内容块条目上限为 32,768——高于 1 MiB 最小合法条目所能容纳的数量——因此只要组装后的轮次未超字节上限，就绝不会因条目数量被拒。`content_items_too_many` 仅作为防数据损坏保护，绝不会成为正常请求的阻碍。

行存储无法容纳的值（如 NUL 字节、科学计数法指数形式数字）会在编译阶段以类型化错误直接拒绝。创建与追加这两个写入入口均要求具备工作区写入权限，与其他所有写入面遵循同一道权限闸门。
