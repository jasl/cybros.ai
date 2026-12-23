# 生命周期钩子

Agent 可以声明在四个关键执行边界触发运行的执行器工具。何时到达这些边界、以及后续工作如何推进由 Nexus 统一掌控；钩子本身的检查逻辑与业务含义则归 Agent 所有。生命周期钩子本质上就是通过常规执行器收件箱投递的普通任务——无需专用的插件加载器，也不引入任何本地 Shell 命令配置格式。

## 声明钩子 {#declare}

在整包配置声明（`PUT /agent_api/v1/profile/configuration`）中包含 `lifecycle_hooks` 字段：

```json
{
  "turn_start": { "tool": "execution_check", "timeout_ms": 30000 },
  "pre_compact": { "tool": "execution_check", "timeout_ms": 30000 },
  "post_compact": { "tool": "execution_check", "timeout_ms": 30000 },
  "stop": { "tool": "execution_check", "timeout_ms": 30000, "max_continuations": 2 }
}
```

- 不需要的事件可直接省略；传 `null` 或 `{}` 表示不启用任何钩子。
- `tool` 指定一个外部执行器工具名称，通过常规工具任务通道提供服务，无需向模型公开暴露该工具。
- `timeout_ms` 取值范围为 `1` 至 `300000`。`stop` 事件还必须额外声明 `max_continuations`（取值 `0` 至 `20`），用作 Agent 允许钩子请求续跑轮次的最大次数上限。
- 只要声明了任一钩子，即便未配置任何模型工具，普通会话回复也会由 Run 驱动；声明钩子的配置同时必须声明有效的审批模式。
- 钩子选择会在每次执行启动时冻结：新输入捕获当时的 profile 配置，而重新生成（regeneration）则复用原 Run 的钩子设置。

| 事件 | 触发边界 | 允许返回的结果 |
| --- | --- | --- |
| `turn_start` | 本次执行发起首个前台模型请求之前（含重新生成与自动回执邮件回复） | 确认放行（Acknowledge） |
| `pre_compact` | 实际执行相应的上下文压缩操作之前 | 确认放行 |
| `post_compact` | 上下文压缩完成之后、后续执行继续推进之前 | 确认放行 |
| `stop` | 正常的最终回答已就绪，且所有未决义务均允许交付该回复时 | 接受结束，或附带反馈信息请求追加下一轮模型调用 |

创建空会话不会触发 `turn_start`；并行分支与后台衍生分支也不会触发它。压缩钩子仅在实际发生上下文压缩操作时运行，而非每次检查上下文体积时都触发。

## 处理钩子任务 {#handle-the-task}

钩子任务的输入载荷包含 `event`、`task_key`、`run_public_id` 以及 `conversation_public_id`（独立 Run 下为 `null`）。用于审阅最终回答的钩子还会额外收到有界的 `output_preview` 与 `output_size_bytes`。轮次中途触发的 `pre_compact` 会携带 `compaction_trigger` 与 `overshoot_bytes`（由 token 上限触发时还会附带 `overshoot_tokens`）。

请在任务提交结果的 `structured_content` 中返回裁决对象：

```json
{ "continue": false }
```

仅针对 `stop` 事件，成功执行的钩子可以请求继续追加模型轮次：

```json
{ "continue": true, "feedback": "Run the pending verification before finishing." }
```

`feedback` 必须为非空白文本、长度不超过 16 KiB 且不含 NUL 字节。其余三个事件只能返回 `continue: false` 予以确认，不能注入反馈、否决完成或干预压缩过程。返回结果中包含任何额外未定义字段都会被拒绝。普通模型调用的工具即便返回相同结构的 JSON 对象，也不会触发任何生命周期钩子语义。

`stop` 续跑保留在同一次执行与同一个回复内，且要求当前执行中存在可继承的前序模型轮次：纯工具编排的执行虽然可以正常确认 `stop`，但若请求 `continue: true` 会以 `hook_requires_model` 失败。续跑产生的新一轮候选回答在准备交付时会再次经过 `stop` 钩子。每一对事件与触发源共享同一个持久化钩子任务节点，因此调度层重试会直接复用该节点。

## 失败处理与强制停止 {#failures-and-forced-stop}

生命周期钩子同样遵循常规的审批求值、任务派发、认领、超时截止与故障修复流程。无论钩子工具报错、超时、返回非法裁决结构，还是超出 `max_continuations` 续跑上限，都会留下可见的失败任务并将 Run 挂起在等待人工介入（attention hold）状态，绝不会静默放行结束。用户发起的强制停止（Force stop）会直接绕过 `stop` 钩子并取消尚未完成的钩子任务——任何钩子都无法阻止一次被强制停止的执行终止。

## 在 rho 中配置 {#in-rho}

rho 在 `plugins["rho.lifecycle_hooks"].configuration`（默认 `{}`）中接受完全一致的配置对象，可通过界面 **Plugins → Lifecycle Hooks** 或命令行 `rho extensions configure rho.lifecycle_hooks` 设置，并由 rho 扩展或独立工具提供方提供对应的工具处理函数。Ruby SDK 则通过 `profile.declare_configuration(lifecycle_hooks: ...)` 暴露该字段。
