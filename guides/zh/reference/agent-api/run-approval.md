---
title: "Run 审批规则"
description: "内核的工具审批阶段——三种模式、来源规则、挂起机制、通配规则语法——以及配置声明围绕轮次调度的生命周期钩子。"
---

# Run 审批规则（Run approval）

每一次工具调用从“就绪（ready）”走向“实际运行（runs）”之间，都必须穿过同一个内核审批阶段。本页说明决定能否穿过该阶段的判定逻辑，以及配置声明围绕所属轮次调度的生命周期钩子。用于结束审批挂起状态的放行（`approve`）与拒绝（`deny`）操作路由详见 [Runs](runs.md)。

## 审批阶段 {#the-stage}

审批是位于“就绪”与“运行”之间的必经内核阶段：在任何模式下，每一次工具调用都会经过该阶段，绝无旁路跳过。决定放行、挂起还是拒绝的依据有三项：冻结在当前 Run 行上的**审批模式（mode）**与**审批规则列表（rule list）**（独立 Run 来自创建外壳；会话驱动轮次来自声明档案的 `configuration`，或单轮输入的收窄覆盖，见[会话](conversations.md)），以及该任务行自身的**来源（origin）**——即是谁编排了这一行任务。

## 来源规则（The origin rule） {#the-origin-rule}

由模型生成的任务行（模型轮次的并行工具调用扇出、任务级子操作或 `delegate_task` 子图）其来源为 `model`，完全受审批模式与规则列表管辖。而通过成员平面任务追加接口直接写入的任务行其来源为 `author`，由内核自身植入的任务行（续航轮次、上下文压缩摘要器、`ask` 等待节点）其来源为 `kernel`：这两类来源默认因其出身而**预获批准**——因为追加任务的主体本身就是有权审批的人，而内核无需向任何人请示——除非某条审批规则显式点名了对应的 `origin` 将其重新纳入管控。这与所有主流编码智能体的行为一致（用户自己在命令行敲下的指令绝不会反过来弹窗找用户二次确认），也是人工执行 `rho append` 或 `--until` 检查从不触发挂起等待的原因。

## 三种审批模式 {#the-modes}

针对由模型编排（`origin: model`）的工具调用，三种模式的判定矩阵如下：

| 模式（`mode`） | 命中 `deny` 规则 | 命中 `allow` 规则 | 命中 `ask` 规则 | 未命中任何规则 |
| --- | --- | --- | --- | --- |
| `bypass` | `failed approval_denied` + 规则自带原因 | 放行，`origin: mode` | 放行，`origin: mode` | 放行，`origin: mode` |
| `ask` | `failed approval_denied` | 放行，`origin: rule` | **挂起（PARKS）** | **挂起（PARKS）** |
| `rules` | `failed approval_denied` | 放行，`origin: rule` | **挂起（PARKS）** | `failed approval_denied` —— `"no approval rule allows NAME"` |

`deny` 在任何模式下、对任何来源都具有最高一票否决权。`ask` 模式默认挂起所有模型工具调用，除非某条 `allow` 规则显式放行（此时规则列表充当免审白名单细化）；`rules` 模式则将规则列表本身作为完整策略，任何未被规则显式覆盖的调用都会直接作为结构化错误数据拒绝返回给模型——例如模型拼错了工具名会立刻收到明确的拒绝反馈，既不会误放行，也不会白白挂起 24 小时等待无人认领的审批；如果某个 Agent 确实希望在 `rules` 模式下实现“未命中默认放行”，只需在规则列表末尾显式写上 `{"tool": "*", "verdict": "allow"}`。至于 `author` 或 `kernel` 来源的任务行，在三种模式下默认均因其来源直接放行，唯有命中显式指明其 `origin` 的 `ask` 规则时才会挂起，命中显式指明其 `origin` 的 `deny` 规则时才会被拒绝。

## 挂起等待（The park） {#the-park}

被挂起的任务行停留在 `needs_approval` 状态，并投递给宿主的 Agent 地址（由人类自己发起的独立 Run 无关联 Agent 地址，仅保留成员平面审批入口），同时在任务行上冻结供审批人审阅的副作用画像（`effect_profile`）并启动 24 小时挂起倒计时：它会以 `approval` 类型出现在该执行器收件箱列表中（[执行器收件箱](executor-inbox.md)），所属 Run 保持 `running` 状态并广播指明该任务的 `approval_required` 事件，同时向收件地址推送 `work_available`（类型 `approval`）唤醒提示。挂起状态通过以下三种途径结束：调用 `approve` 或 `deny` 裁决接口；24 小时倒计时届满——按任务自身的 `on_failure` 策略落为 `timed_out approval_expired`，下一轮模型将读到 `"Nobody approved this tool call before it expired."`；或者所属运行被停止（Stop）。显式吊销执行器地址只会清空挂起任务行的收件执行器地址（记录带详情的 `task_readdressed` 事件）而不会令任务直接失败，成员平面的人工审批入口依然可以正常裁决；而移除整个 Agent 则会围栏拦截该应用的全部凭据并异步强制停止相关 Run，其中挂起的任务行随常规停止路径一并取消。

## 规则语法（The rule grammar） {#the-rule-grammar}

`approval_rules` 是一个 JSON 数组，每条规则为至多包含以下六个键的 JSON 对象：

```json
[{"tool": "bash|start_process", "path": "command", "match": "*git push*--force*",
  "verdict": "deny", "reason": "force push rewrites history others may hold; a person can run it"},
 {"tool": "write|edit", "path": "path", "match": "*.env", "verdict": "deny"},
 {"tool": "memory_*|ask|delegate_task|code|skill", "verdict": "allow"},
 {"tool": "bash|start_process", "path": "command", "match": "ls*", "verdict": "allow"},
 {"tool": "bash", "verdict": "ask", "origin": "author"}]
```

- `tool`（必填）：以 `|` 分隔的多段通配模式，每段均为**首尾锚定（ANCHORED）**匹配——`bash` 仅精确匹配 `bash`，`memory_*` 匹配所有以 `memory_` 开头的记忆工具。内核工具别名按解析后的底层规范执行名匹配。Runner 路由工具同时匹配底层服务名与已捕获的模型可调用名：因此写 `bash` 会覆盖所有路由到各台 Runner 的 `bash`，而写 `bash__0123456789ab` 则仅精准命中那一个特定可调用名及其绑定的目标 Runner。Nexus 托管的 MCP 路由工具**仅**匹配已捕获的可调用名称。每条规则按声明顺序求值一次；针对底层服务名的 `deny` 或 `ask` 依然优先于针对可调用名的 `allow`。参数路径匹配始终基于别名映射还原后的实际输入键名。
- `verdict`（必填）：`allow | ask | deny`。
- `path`（可选）：深入 `tool_input` 的点分键路径（如 `command`、`edits.0.path`）——遇到 JSON 对象按属性名向下查找，遇到 JSON 数组按非负整数下标查找，遇到其他类型则停止下钻。省略 `path` 时整条规则针对工具本身生效；指定了 `path` 但省略 `match` 时，只要该路径处存在可提取文本即视为命中。
- `match`（可选，必须配合 `path` 使用）：针对目标路径文本执行的**首尾锚定**通配匹配——仅 `*`（匹配包括换行符在内的任意字节序列）与 `?`（匹配单个字节）具有特殊含义，其余所有字符均按字面匹配，因此匹配中间子串必须在前后加上 `*`。目标路径文本提取规则为：字符串原样取值；完全由标量组成的一维数组以**单个空格**拼接（例如 `["rm", "-rf", "/"]` 提取为 `rm -rf /`）；其余任何形态——字段缺省、JSON 对象、嵌套数组或单独的数值——均视为**不匹配**（在 `bypass` 模式下，不匹配 `deny` 规则即放行）。
- `reason`（可选，文本）：拒绝时写入 `error.detail` 的原因说明，最多保留前 256 字节。
- `origin`（可选，`model | author | kernel`，默认为 `model`）：指定本条规则管辖哪一来源编排的任务行。

规则求值会收集**所有**命中的规则并按严格优先级裁决：`deny` 最高，其次 `ask`，最后才是 `allow`（与 Codex / Claude Code 的严格安全准则一致——任何一条命中的 `deny` 绝不会被排在后面的 `allow` 推翻），若有多条 `deny` 命中则采用第一条 `deny` 的 `reason`；未命中任何规则时交由当前 `approval_mode` 裁决。仅支持确定性通配符（Glob），不支持正则表达式。内核从不理解任何具体工具参数的业务语义：键路径由 Agent 自己编写，求值器仅将 `tool_input` 视为不透明 JSON 按路径读取。整份规则列表在保存配置声明时严格校验——出现第 7 个未知键、缺少 `tool`、`verdict` 超出三个枚举值、`origin` 超出三个枚举值、有 `match` 却无 `path`、包含空路径段或通配符无法编译均会当场拒绝——受 64 KiB `envelope_bound` 约束，不设单条数组长度硬限制。

## 生命周期钩子与 MCP 审批目标 {#lifecycle-hooks}

Agent 可通过其[配置声明](profile-configuration.md)设置 `lifecycle_hooks`。Nexus 将钩子声明冻结在每次执行上，并在 `turn_start`、`pre_compact`、`post_compact` 与 `stop` 四个时机将指定的执行器工具作为常规任务调度执行。钩子工具独立于面向模型公开的工具列表：轮次开始钩子与压缩前后钩子只需确认事件完成；`stop` 钩子则既可以验收放行候选最终回答，也可以附带反馈意见请求有界次数的模型续航轮次。钩子执行失败遵循常规的待处理关注（attention）、重试与放弃流程；用户发起的显式强制停止（Force Stop）会直接取消钩子工作，绝不会向钩子征求停止许可。

事件触发时序详见[生命周期钩子指南](../../build/lifecycle-hooks.md)，钩子任务的输入载荷与结果提交协议详见[执行器收件箱](executor-inbox.md#lifecycle-hook-tasks)。

针对 MCP 工具的审批规则匹配冻结的可调用名称。其任务 `target` 包含 `kind: "mcp"`、`connection_public_id`、`display_name`、`account_label` 与 `tool_name`：Nexus 在创建任务时拍下连接名称与可选账号标签快照，此后重命名连接不会改变既有任务上的标签展示（若无显示名称则回退展示连接 ID），远端原始工具名保存在 `tool_name` 中。在向用户展示审批确认单时，请将该 `target` 与调用参数及 `effect_profile` 一并呈现。MCP 工具固定采用保守副作用画像：`write`、具破坏性（destructive）、开放作用域（open-scope）、非幂等且不支持自动对账（reconciliation: `none`）；远端 MCP 服务返回的只读或幂等注解不会放宽这一安全画像。
