# 审批模式与规则

审批（Approval）是内核位于任务“就绪（ready）”与“执行（runs）”之间的一道必经关卡：所有工具调用在任何模式下都必须穿过它，绝无旁路跳过。决定调用能否放行的是冻结在当前 Run 上的**审批模式（mode）**、**规则列表（rule list）**，以及该任务行的**来源（origin）**——即谁写入了这条调用。

## 审批模式 {#modes}

针对模型生成的工具调用：

| 模式 | 命中 `deny` 规则 | 命中 `allow` 规则 | 命中 `ask` 规则 | 未命中任何规则 |
| --- | --- | --- | --- | --- |
| `bypass` | 以 `approval_denied` 及规则原因失败 | 放行 | 放行 | 放行 |
| `ask` | 以 `approval_denied` 失败 | 放行 | 挂起等待审批 | 挂起等待审批 |
| `rules` | 以 `approval_denied` 失败 | 放行 | 挂起等待审批 | 以 `approval_denied` 失败：`"no approval rule allows NAME"` |

`deny` 规则在所有模式下对所有来源一律生效，具有最高否决权。`ask` 模式会挂起每一次模型工具调用，除非被某条 `allow` 规则显式放行。`rules` 模式本身就是完整策略：凡未被规则点名允许的调用都会直接拒绝并作为错误数据返回给模型读取——因此模型拼错工具名会立即收到拒绝报错，绝不会误放行，也不会白白挂起等待 24 小时。如果 Agent 希望在 `rules` 模式下对“未命中的其余工具默认放行”，必须在规则列表末尾显式编写 `{ "tool": "*", "verdict": "allow" }`。

## 任务来源（Origin） {#origin}

- 由模型生成的任务行属于 `model` 来源，受上述审批模式与规则约束。
- 通过任务追加接口（tasks door）由客户端显式编排写入的任务行属于 `author` 来源；由内核自身植入的任务行（如续跑轮次、摘要器、`ask` 等待节点）属于 `kernel` 来源。这两类来源默认依其出身预先获批——追加者本来就有权批准，而内核无需向任何人请示——除非某条规则显式指定了对应的 `origin` 将其重新纳入审查（不过 `deny` 规则始终对所有来源生效）。人类用户亲自发起的命令行操作不会被重复弹窗拦截。

## 挂起等待（Park） {#the-park}

被挂起待审的调用停留在 `needs_approval` 状态，投递目标指向宿主会话的 Agent，其上冻结了供审批人审阅的副作用属性（`effect_profile`），并启动 24 小时倒计时。它会以 `approval` 类型出现在该应用的收件箱中，同时 Run 发布 `approval_required` 事件并保持 `running` 状态，向目标地址发送 `work_available` 唤醒提示。挂起状态通过以下三种方式之一结束：由成员调用 `approve` 或 `deny` 裁决、24 小时倒计时到期（按该任务行自身的失败策略以 `timed_out` 状态及 `approval_expired` 结案，下一轮模型会读到无人批准的事实），或会话执行被 Stop 终止。

执行 Stop 会将挂起中的待审调用与其他尚未启动的工作一并取消。吊销某个执行器只会清空已挂起任务行的通知目标地址，而不会令该任务直接失败——人工依然可以通过成员平面接口正常完成审批。

## 规则语法 {#rule-grammar}

`approval_rules` 是一个 JSON 数组，每条规则是一个最多包含以下六个键的对象：

```json
[
  { "tool": "bash|start_process", "path": "command", "match": "*git push*--force*",
    "verdict": "deny", "reason": "force push rewrites history others may hold; a person can run it" },
  { "tool": "write|edit", "path": "path", "match": "*.env", "verdict": "deny" },
  { "tool": "memory_*|ask|delegate_task|code|skill", "verdict": "allow" },
  { "tool": "bash|start_process", "path": "command", "match": "ls*", "verdict": "allow" },
  { "tool": "bash", "verdict": "ask", "origin": "author" }
]
```

| 键 | 含义 |
| --- | --- |
| `tool`（必填） | 以 `\|` 分隔的锚定通配符（anchored globs）。内核工具别名按解析后的规范执行名匹配。Runner 路由同时匹配其服务端工具名与已捕获的模型调用名：`bash` 会覆盖所有路由到 `bash` 的工具，而 `bash__0123456789ab` 仅精确选中某一具体调用名与目标；同时，针对服务端工具名的 `deny` 或 `ask` 优先级仍高于针对调用名的 `allow`。Nexus MCP 路由仅匹配已捕获的调用名。 |
| `verdict`（必填） | `allow`、`ask` 或 `deny` |
| `path` | 指向 `tool_input` 内部字段的点分路径，如 `command`、`edits.0.path`。省略时整条规则匹配该工具本身；提供 `path` 但省略 `match` 时，只要该路径下存在非空文本即视为命中。 |
| `match`（需配合 `path`） | 对 `path` 所指文本执行的锚定通配匹配。仅 `*`（匹配任意字符，含换行符）与 `?`（匹配单字节）具有特殊含义；匹配中间子串需在首尾加上 `*`。字符串按原样匹配；标量数组会以单个空格拼接后再匹配（例如 `["rm", "-rf", "/"]` 会被视作 `rm -rf /`）；其他类型一律不匹配。 |
| `reason` | 拒绝时写入 `error.detail` 的原因说明，截取前 256 字节 |
| `origin` | `model`（默认）、`author` 或 `kernel` |

求值器会收集所有命中的规则，并按 **`deny` 优先于 `ask`、`ask` 优先于 `allow`** 的铁律裁决——Agent 配置的 `deny` 绝不会被排在后面的 `allow` 推翻。规则仅支持通配符（glob），不支持正则表达式。内核从不理解任何工具参数的业务语义：路径由 Agent 自行定义，求值器只是按路径把 `tool_input` 当作不透明 JSON 读取。规则列表在配置声明阶段校验，总大小上限为 64 KiB。

## 单次请求收紧权限 {#tightening-per-request}

单条输入可以通过 `tool_names` 缩减本次可用工具集，并设置更严格的 `approval_mode`，但绝不能放宽常驻声明的权限边界。由内核回执邮件（kernel mail）触发的回复也必须保持不低于当前 profile 配置严格程度的审批级别。

## 人工追问（Questions） {#questions}

`ask` 是内核内置工具，用于向人类用户发起带提示文本、可选选项列表及 24 小时截止时间的挂起提问。调用期间 Run 保持 `running` 状态并发布 `awaiting_human` 事件，对应任务停在 `awaiting_input` 状态。如果某个 `ask` 是客户端通过任务追加接口（tasks door）显式编排写入的，追加回执中会返回专属的 `resolution_token`，由该客户端自行直接作答，不会打扰其他终端用户。提问超时未答会使 Run 停留在等待人工裁决的挂起状态，而不会当作成功放行。

## 结案人工决策 {#resolve-decisions}

所有需要人类拍板的事项都遵循同一条准则：**机器在执行器平面认领和提交任务，人类在成员平面做出决策。** 追问（`ask`）与工具审批（`approval`）本质上都是*人工决策（decision）*——两者的区别仅在于展示载荷与结案所调用的接口动作。

| 决策类型 | 如何获知 | 如何结案 |
| --- | --- | --- |
| 人工追问（`ask`） | Run 的 `lifecycle` 流收到 `reason: awaiting_human` 的 `attention_required` 事件；读取该任务可见状态为 `awaiting_input`，内含 `prompt`、`options` 与 `multi` | 调用 `POST …/runs/{id}/tasks/{key}/resolution` 并传入 `content`（拒绝作答传 `outcome: failed`）；模型自主发起的 `ask` 无需令牌，客户端编排写入的 `ask` 需携带追加回执中的 `resolution_token` |
| 工具审批 | 收到 `reason: approval_required` 的 `attention_required` 事件；读取该任务可见状态为 `needs_approval`，内含 `tool_name`、`tool_input` 与已冻结的 `effect_profile` | 调用 `POST …/tasks/{key}/approve` 或 `…/deny`（可附带拒绝原因） |

两类操作都必须使用应用的**成员（member）**凭据：结案时服务端会在记录上落盘实际决策主体（`resolved_by` 或审批来源），因此执行器传输凭据无权代劳。如果你的应用同时运行了执行器，其收件箱也会将相同的提问与审批列为 `ask` 和 `approval` 行，并通过 Action Cable 收到 `work_available` 提醒——但这仅是低延迟通知，绝不是让你去认领或提交的任务；对它们调用认领或提交接口会直接返回 `409 not_claimable_kind`。

最简单的接入循环是：订阅会话的 `lifecycle` 流（或轮询 Run 状态），逐一读取 `attention_required.blocked_task_keys` 点名的任务，将问题或待审工具调用展示给用户，再调用对应的成员平面动作接口。整个过程无需抢时间：除了决策本身自带的 24 小时挂起窗口外没有其他催促时钟；即便超过 24 小时过期，Run 也会稳妥停在等待 `retry` 或 `abandon` 的状态。

Ruby SDK 将这一循环封装成了 `run_context.decisions`：每个等待人工处理的任务对应一个 `Decision` 对象，直接暴露问题属性（`prompt`、`options`、`multi`）或工具调用详情（`tool_name`、`tool_input`），并提供终结动作方法 `answer(content:)`、`approve` 与 `deny(reason:)`：

```ruby
client.workspace(workspace_id).runs.run(run_id).decisions.each do |decision|
  decision.ask? ? decision.answer(content: "Now") : decision.approve
end
```

rho 的 `GET /asks` 控制路由正是基于自身收件箱实现的这一循环；其浏览器 WebUI、Telegram 与编辑器集成最终全都通过成员平面完成决策结案。

对于 MCP 工具，规则中的 `tool` 模式匹配的是已捕获的模型调用名（例如 `work_search`），即便远程服务上的原始工具名叫 `search`。这使得应用能够针对不同的外部账号连接施加差异化的审批策略。审批界面会完整展示连接名称、非机密的账号标签、远程工具原名与调用参数；批准单次调用不会授予连接管理权限或恢复已吊销的访问授权，且 `ask` 裁决复用既有的 Run 写入权限，不要求额外的人类专属角色。
