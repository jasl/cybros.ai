# 持久事件与实时流

HTTP 负责承载业务命令、当前权威状态与保留期内的持久事件重放；Action Cable 仅用于降低投递延迟。WebSocket 连接处于打开状态，既不代表当前有任务可做，也不代表执行已成功，更不能保证每一帧消息都未曾丢失。

## 四类事件与数据流 {#the-feeds}

| 数据流 | 用途 | 断线与恢复方式 |
| --- | --- | --- |
| `events` | 带资源内单调递增序号的持久化资源事件 | 从上次成功消费的游标（cursor）发起 HTTP 重放；若历史已超出保留期被清理，则直接从当前资源状态重建 |
| `lifecycle` | 过滤后的持久化生命周期事件：会话与 Run 上的 `turn_status`、`attention_required`、`conversation_ended`、`conversation_taken_over`（`InferenceRequest` 上为 `run_status` 与 `result`） | 与 `events` 相同的 HTTP 重放（按类型过滤） |
| `transcript` | 文本增量（delta）、重置通知与落定文本快照 | 直接通过 HTTP 读取当前候选变体（variant）或任务输出；此类帧没有重放日志 |
| `progress` | 临时工具输出、进程日志与内核阶段耗时 | 重连后继续接收后续新帧；最终结果以持久化的任务结果为准 |
| 执行器收件箱通知 | `work_available` 与 `work_canceled` 低延迟唤醒提示 | 轮询 HTTP 收件箱与当前持有的认领（claim）状态 |

依附于会话的 Run 将事件发布在所属会话的流上；独立 Run（standalone run）则在自身资源地址上承载同构事件流。每条消息都通过 `resource: { type, public_id }` 标明宿主资源。全部 27 种事件类型的完整定义见[事件字典参考](../reference/events.md)。

## 游标重放 {#replay}

```http
GET …/conversations/{conversation_id}/events?after={cursor}&limit={n}
```

重放接口按升序返回事件序列、不透明的 `next_after` 游标以及已提交的水位线 `watermark`。即使旧事件因到期而被清理，`watermark` 依然保留：如果重放返回空页，但 `watermark` 大于你已消费的最后序号，说明部分已提交的推进记录已不可重放——此时应直接读取资源的持久化当前状态完成同步，切勿凭空拼凑缺失事件。事件重放固定保留 30 天窗口，独立于执行明细保留期设置。

## 持久化消费循环 {#a-durable-follower}

1. 订阅 Action Cable 频道并等待订阅确认帧。
2. 先在内存中缓冲实时到达的事件，同时从本地已保存的游标开始拉取 HTTP 重放，直至追平首次响应返回的 `watermark`。
3. 按宿主资源身份与事件序号归并去重，且仅在业务处理成功后才推进本地保存的游标。
4. 断线重连时，重复执行同一套恢复流程。

请始终将服务端返回的游标视为不透明字符串。三款官方 SDK（Ruby 的 `KernelFeed` / `input_execution`、TypeScript 的 `DurableFeed` / `inputExecution`、Rust 的 `KernelFeed` / `InputExecution`）均已内置这套协同逻辑：`refresh` 负责跟踪单条已受理输入，而 `recover` 则读取该执行的当前状态与正文内容，且仅沿其自动回退（fallback）链追踪，绝不会拿手动重新生成（manual regeneration）的当前活跃候选回答张冠李戴。轮询与恢复接口的用法详见[官方 SDK 总览](sdks.md)。

## 文本与状态彼此独立 {#text-and-status-are-separate}

终态事件可能先于、晚于最后一帧文本到达，甚至在未收到文本帧的情况下单独到达。当你已观察到终态但尚未拿到落定文本时，请通过 HTTP 读取权威文本并覆盖本地累积的流式草稿。在将异步读取结果写回界面前，请再次核对轮次、变体或任务身份，防止上一轮回答覆盖用户新选中的内容。

## Action Cable 频道 {#cable-channels}

会话频道与独立 Run 频道支持以 `items: "events" | "lifecycle" | "transcript" | "progress"` 订阅；`InferenceRequest` 频道支持 `items: "events" | "lifecycle"`。进度帧封装在 `{ frame }` 而非 `{ event }` 下发，且在每个内核进程内按每个键限流为每 250 ms 最多一帧，超出频率的中间帧在确认后直接丢弃。执行器则按执行器身份订阅各自的收件箱频道。

## 订阅期间仍需轮询 {#polling-while-subscribed}

即使 Action Cable 订阅处于活跃状态，执行器也必须保持周期性 HTTP 轮询。每次有界收件箱扫描都应完整排空至末尾，再从头开始下一轮扫描；实时通知的作用只是提前唤醒下一轮扫描。认领（claim）、续期（extend）、提交结果（commit）与取消判定始终是 HTTP 操作。

## 为什么不设 Webhook {#why-there-are-no-webhooks}

Nexus 绝不主动向外部应用发起入站连接；所有组件均以出站方式主动连接 Nexus。带游标的持久化事件重放完整覆盖了 Webhook 所需的集成语义，同时无需你的应用暴露公网回调端点，且任何故障恢复重连都走完全相同的代码路径。
