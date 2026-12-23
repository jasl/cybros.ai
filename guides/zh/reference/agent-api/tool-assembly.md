# 工具组装与路由（Tool assembly）

`POST /agent_api/v1/tools/assembly` 预览投影新工作将从某个 Agent 所选工具来源中获得的可调用工具声明与执行环境元数据。它复用与真实任务准入完全相同的底层组装引擎，但不会创建任何会话（Conversation）、运行（Run）、任务（Task）、后台作业或模型请求，也不会修改任何档案配置或默认 Runner 选择。

```http
POST /agent_api/v1/tools/assembly
```

调用方必须出示 Agent 的成员平面凭据。人类成员调用会收到 `403 not_agent`；缺失凭据、无效凭据或使用执行器传输凭据调用会收到 `401 unauthorized`。

## 请求 {#request}

`default_runner_executor_public_id` 为必填且可为 `null`：传入 UUID 选择对应的合资格 Runner；传入 `null` 表示不选择任何默认 Runner。服务端绝不会替应用猜测挑选候选 Runner。

省略 `configuration` 时，默认使用当前认证 Agent 的常驻[档案配置声明](profile.md)：

```json
{
  "default_runner_executor_public_id": null
}
```

可选的 `agent_public_id` 用于选择调用方自身，或其名下仍共享同一位人类监护人（steward）的活跃命名 Agent（named Agent）：当省略 `configuration` 时读取该命名 Agent 的常驻声明；无论使用常驻声明还是内联 `configuration`，均按该 Agent 当前监护人名下的 MCP 连接与 Runner 分配资格进行校验。无关、未激活或已转移监护人的 Agent 返回 `404 not_found`。

或者，也可传入 `conversation_public_id` 以读取某个可见会话的回答方 Agent 及其已捕获的执行工具来源——在常驻档案发生变更后，如需继续推进基于声明派生的子会话或其分叉会话，该选项尤为实用。`conversation_public_id` 不能与 `configuration` 或 `agent_public_id` 同时传入（执行主体直接取自该会话）。此时可空的 `default_runner_executor_public_id` 选择器仍为必填；本次只读预览不会修改会话保存的默认 Runner，也不会暴露会话捕获的完整提示词与委派目录。

若想在不保存修改的前提下预览测试另一份配置声明，可将 `configuration` 作为包含以下字段的对象传入：

| 字段 | 含义 |
| --- | --- |
| `tool_definitions` | 显式函数工具声明与紧凑内核工具别名；省略、`null` 或 `[]` 表示无显式声明。 |
| `kernel_tools` | 要导入的精确内核工具规范名列表；省略、`null` 或 `[]` 表示不导入。 |
| `runner_executor_public_ids` | 有序、不重复的候选 Runner UUID 列表；省略、`null` 或 `[]` 表示不声明候选。 |
| `mcp_tools` | 从当前监护人名下 MCP 连接中精确挑选的 `{connection_public_id, tool_name, name}` 列表；省略、`null` 或 `[]` 表示不导入。 |
| `runner_tool_names` | 与所选默认 Runner 宣告的模型工具求交集的精确服务工具名白名单；省略或 `null` 导入其全部常规模型工具，而 `[]` 则不导入任何工具。当前未提供的名称不会报错，仅不产出工具。 |

携带 `mcp: {server_key, tool_name}` 标记的 Runner 侧 MCP 工具宣告会被排除在 Runner 自动全量导入之外：应用通过显式 Runner 工具路由按需挑选这些 MCP 工具，从而确保切换默认 Runner 不会意外恢复已被禁用的 MCP 工具。

显式传入 `configuration` 会在本次请求中完整替换档案的工具来源，而非增量补丁；传入空对象 `{}` 将组装出空工具集，其余无关配置字段会被忽略。此处适用与 Agent 档案完全一致的声明语法、导入规则与体积上限校验。即便 `kernel_tools` 为空，在 `tool_definitions` 中显式声明的标准工具与别名依然正常启用。

```json
{
  "default_runner_executor_public_id": "01900000-0000-7000-8000-000000000051",
  "configuration": {
    "tool_definitions": [],
    "kernel_tools": ["nexus.memory.read"],
    "runner_executor_public_ids": ["01900000-0000-7000-8000-000000000051"],
    "runner_tool_names": ["read"]
  }
}
```

所选的默认 Runner 必须包含在声明的候选列表内，且对声明所属的回答方 Agent 当前合资格。合资格判定依据当前的生命周期状态、凭据有效性与分配范围（`assignment_scope`）；WebSocket 实时在线状态不会影响选中或拒绝某个 Runner。唯有被选中的这一个默认 Runner 会贡献自动导入工具；不含模型描述或 Schema 的纯运维向（operator-only）能力宣告会被自动排除。非空的 `runner_tool_names` 仅导入该默认 Runner 模型宣告中精确匹配的工具名：既不要求白名单里的每个工具都必须已安装，也不会跨其他候选 Runner 拼凑补齐缺失工具。

## 响应 {#response}

成功返回 `200`，包含两个顶层字段：

```json
{
  "tool_definitions": [],
  "environment": {
    "default_runner_executor_public_id": null,
    "executors": [],
    "runner_candidates": []
  }
}
```

`tool_definitions` 按规范可调用名称排序，包含已完成宏渲染的完整工具声明（含别名映射信息、Runner 与 MCP 路由以及任何 `defer_loading` 注解）。这是向模型供应商做投影裁剪之前的全量组装工具声明。导入的 Runner 工具保留其宣告的 Schema 与底层服务工具名；若发生名称冲突，系统会分配稳定的带来源限定可调用名——应用应直接使用此处返回的名称，切勿自行拼接推导。

`environment.executors` 与 `environment.runner_candidates` 中的每一行均包含 `runner_executor_public_id`、`display_name` 以及该 Runner 宣告的 `environment` 对象。其中 `executors` 描述当前选定的默认 Runner 以及任何被显式工具路由引用的 Runner；`runner_candidates` 按声明顺序返回当前合资格的候选 Runner（不合资格或未知的候选不产出元数据）。显式指定的 Runner 工具路由仍独立执行各自的资格校验与工具存在性检查。

该接口返回的是对当前配置声明与服务宣告的即时观测结果，既不预留资源，也不保存执行快照。客户端可使用返回的可调用工具名构造新会话输入的 `tool_names` 收窄列表；后续实际创建执行时仍会基于当时的实时状态重新组装并冻结声明。配置变更后再次调用本接口可能返回不同结果。本接口无需 `Idempotency-Key`。

## 拒绝码 {#refusals}

错误响应采用标准的 [Agent API 错误信封](../agent-api.md#errors)。

| 状态码 | 错误码 | 含义 |
| --- | --- | --- |
| `400` | `parameter_missing` | 缺少必填的可空默认 Runner 选择器，或传入的 `configuration` 不是 JSON 对象。 |
| `400` | `parameter_invalid` | 同时传入了 `conversation_public_id` 与 `configuration` 或 `agent_public_id`。 |
| `401` | `unauthorized` | 未提供有效的 Agent API 成员平面凭据。 |
| `403` | `not_agent` | 当前认证成员不是 Agent。 |
| `404` | `not_found` | 所选 Agent 不在调用方活跃定义范围内，或所选会话不可读。 |
| `422` | `validation_failed` | 显式 `configuration` 未通过工具声明或导入语法校验；错误消息中会标明具体字段与校验码。 |
| `422` | `runner_not_declared` | 所选默认 Runner 不在声明的候选列表之内。 |
| `422` | `runner_not_eligible` | 所选默认 Runner 或显式路由指向的 Runner 未知或当前不合资格。 |
| `422` | `tool_not_served` | 显式指向具体 Runner 的路由引用了目标 Runner 未提供的工具。 |
| `422` | `mcp_connection_unavailable` | 所选 MCP 连接未知或对回答方 Agent 不可用。 |
| `422` | `mcp_tool_unavailable` | 指定的远端工具不在该 MCP 连接当前的目录中。 |
| `413` | `content_too_large` | 组装后的工具声明超出共享工具声明体积上限。 |

其他工具声明语法拒绝（例如 `duplicate_tool_name`）同样返回 `422`。一旦组装被拒绝，响应中不会返回残缺的工具或环境投影。

Ruby SDK 将此读取接口封装为 `client.tools.assemble(default_runner_executor_public_id: nil, configuration: nil, conversation_public_id: nil, agent_public_id: nil)`，返回带有 `tool_definitions` 与 `environment` 的 `Api::ToolAssembly` 对象。
