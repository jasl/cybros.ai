# 官方 SDK 总览

官方 SDK 通过强类型资源封装、凭据生命周期管理与执行观察器，面向不同语言暴露完全一致的 Nexus HTTP 契约。你可以根据应用技术栈自由选择开发语言——无论使用哪种语言，持久化的底层执行状态始终由 Nexus 统一托管。

| 语言 | 包名称 | 调用风格 |
| --- | --- | --- |
| [Ruby](sdk-ruby.md) | `cybros_agent` | 同步 HTTP 客户端，附带可选的 Async 实时流模块 |
| [TypeScript 与 JavaScript](sdk-typescript.md) | `@cybros/agent` | 基于 Node.js 的 Promise 与异步迭代器（async iteration） |
| [Rust](sdk-rust.md) | `cybros-agent` | 基于 Tokio 的异步客户端，附带可选实时流特性 |

请直接通过仓库相对路径引用这些源码包；面向公共包仓库的独立发布流程与源码 SDK 解耦。

## 契约与兼容性策略 {#contracts-and-compatibility}

请从同一次代码检出（checkout）中配套使用 Nexus、各语言 SDK、`contracts/nexus/v1` 以及本套文档。[API 参考文档](../reference/index.md)定义了权威的公开传输契约；跨语言共享测试夹具（fixtures）负责锁定请求/响应载荷、接口覆盖面与未知枚举值的容错行为。根据[正式发布前的兼容性策略](../overview/release-and-compatibility.md)，在正式发版前接口可连同服务端实现、客户端与文档一并演进更新。当前已确认的源码 API 基线对应 Git 标签 `sdk-api-baseline-2026-10-15`。

每款 SDK 都遵循各自语言的原生命名与类型习惯：协议字段保持 `snake_case`，公开资源标识统一为 UUID，不透明的工具参数与结构化输出完整保留原始 JSON 键名。新增的服务端状态值与事件名在旧客户端上依然保持可读；而涉及授权平面与令牌类型的鉴别字段一旦遇到不受支持的值则会严格拒绝，因为这些字段直接决定权限边界。

## 凭据与资源归属 {#credentials-and-ownership}

三款 SDK 均将成员平面的 `Client`、执行器传输平面的 `ExecutorClient` 与人类平台平面的 `PlatformClient` 严格拆分为独立客户端。人类登录 Session 专门用于鉴权 Platform 调用；Conversation、Run 与 Task 保留各自的执行层语义，登录 Session 绝不是执行句柄。详见[凭据与权限平面](credentials-and-planes.md)。

凭据与持久化存储端口由宿主应用提供——SDK 本身绝不主动读写任何本地文件、目录或日志。构造资源句柄本身不触发任何网络 IO，直到实际调用操作方法时才会发出请求。支持幂等的创建操作一律要求调用方显式传入幂等键；客户端不会自动重试写操作，也不会自动跟随 HTTP 重定向。取消本地事件流或 `InputExecution` 观察器仅结束本地等待，服务端取消输入与停止 Run 必须显式调用对应命令。唯一带托管清理的组合辅助器是 Ruby 的 `wait_for_tool_result`：它会在单任务 Run 以失败终态结束或超出显式设定的 `patience` 期限后主动停止该 Run（但中断本地等待本身不会停止服务端工作）；TypeScript 与 Rust 的工具结果等待器则始终只做纯观察，即使本地等待超时也不自动停止 Run。

成员平面、执行器平面以及受支持的平台平面资源在三款 SDK 中遵循同一份契约。Platform 管理员移除用户命令刻意不纳入类型化 SDK 资源，该工作流专归运维工具持有。系统升级进度使用既有的有界 SSE 观察接口，流断开时绝不会自动重复提交升级指令。

## 观察执行状态 {#observe-an-execution}

使用成员客户端上的 `work` 资源执行跨工作区查询：

| 查询能力 | Ruby | TypeScript | Rust |
| --- | --- | --- | --- |
| 全局 Run 列表 | `client.work.runs(...)` | `client.work.runs(...)` | `client.work().runs(&query)` |
| 可操作 Run 候选 | `client.work.run_candidates(...)` | `client.work.runCandidates(...)` | `client.work().run_candidates(&query)` |
| 待处理关注项（Attention） | `client.work.attention(...)` | `client.work.attention(...)` | `client.work().attention(&query)` |
| 工作用量报表 | `client.work.report(...)` | `client.work.report(...)` | `client.work().report(&query)` |
| 工作用量与延迟分析 | `client.work.analysis(...)` | `client.work.analysis(...)` | `client.work().analysis(&query)` |

上述只读查询基于当前成员的实时访问权限过滤，返回强类型的 Run 分页列表、待处理任务分页列表及工作报表；修改类命令仍保留在各自具体的作用域资源句柄上。支持的过滤条件与指标定义详见 [运行（Runs）](../reference/agent-api/runs.md)、[待处理关注项（Attention）](../reference/agent-api/attention.md) 与 [工作用量报表](../reference/agent-api/work-report.md)。

提交会话输入时，请将提交前的事件流位点（position）与受理返回的 Input UUID 一并保存。会话级的 `InputExecution` 会将该 Input 与其最初生成的 Turn、Variant 及 Run 精确关联，并沿着该候选变体的自动回退（fallback）链追踪，绝不会把后续新输入或手动重新生成的回答冒充为本次请求的结果；手动重新生成请凭其自身返回的身份单独观察。独立 Run（standalone run）则直接读取其自身的 Run 状态、事件流与任务结果；若创建独立 Run 时丢失响应，携带完全相同的请求体与幂等键重发即可找回原 Run 及其初始任务回执（完整的 64 字符 SHA-256 十六进制摘要可直接满足 [Run 创建幂等键长度限制](../reference/agent-api/runs.md#idempotency)）。

持久化事件流通过 HTTP 重放完成断线恢复，且仅在消费处理成功后才推进位点；遇到重连或序号断层时会自动衔接重放，而超出保留期被清理的历史则需要显式读取当前资源状态恢复。流式文本（transcript）与进度帧（progress）属于瞬态通知，不携带持久化位点。结束本地观察不会停止已受理的服务端工作。详见[持久事件与实时流](events-and-streaming.md)。

强类型的 `Steps` 构建器与经目录校验的 `Toolsets` 用于向 Nexus 编排提交任务。针对特定模型家族的提示词/工具格式适配包属于应用层策略，现有的 Ruby 辅助模块并不构成额外的跨语言 Nexus 内核契约。

## 配套运维与参考工具 {#operator-tooling}

- [cmctl](../operate/cmctl.md)：构建在 Ruby Platform 客户端之上的人类运维命令行工具。
- [rho](../reference/cli.md)：官方参考智能体应用，内置完整的连接、配置管理与终端请求命令。
