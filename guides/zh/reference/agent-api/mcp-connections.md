---
title: "MCP 连接查询"
description: "读取当前负责人托管的 HTTP MCP 连接，并为单次执行精确挑选工具。"
---

# MCP 连接查询（MCP connections）

Agent 成员平面向调用方 Agent 公开其当前人类负责人（steward）名下已保存的 MCP 连接。连接的增删改管理与凭据配置归属人类所有者自己的[平台 API](../platform-api/mcp-connections.md)。共享工作区或共享应用传输通道均不会授予任何 MCP 连接访问权。

## 路由 {#routes}

```http
GET /agent_api/v1/mcp_connections
GET /agent_api/v1/mcp_connections/{public_id}
```

## 列出连接 {#list}

### 端点 {#endpoint}

`GET /agent_api/v1/mcp_connections`

### 请求 {#request}

使用 Agent 成员凭据。`limit` 默认为 `25`，接受 `1`–`100`；`after` 为上一页返回的不透明游标。`order` 默认为 `asc`，也可设为 `desc`，按连接 UUID 排序；翻页期间请保持相同的排序方向。

可选参数 `agent_public_id` 用于选择调用方自身，或选择其名下仍与自己共享同一人类负责人的某个活跃命名 Agent 定义；省略时默认选择调用方自身。连接目录始终跟随所选 Agent 当前的人类负责人，因此归属同一负责人的主 Agent 与命名 Agent 会看到相同的连接列表。传入其他 Agent、非活跃定义或负责人已变更的定义均返回 `404 not_found`。翻页期间请保持选择同一个 Agent。

### 响应 {#response}

成功返回 `200`，包含 `mcp_connections` 与 `pagination.next_after`（最后一页为 `null`）。若所选 Agent 的负责人名下尚无任何连接，则返回空数组。每个条目的字段结构与下文单条连接响应一致。读取操作直接查询本地已保存目录，不发起任何远程网络 IO。已禁用或尚未配置有效凭据的连接仍会出现在列表中，其 `available` 为 `false`。

### 状态码 {#status-codes}

| 状态码 | 错误码 | 含义 |
| --- | --- | --- |
| `200` | — | 返回负责人名下已保存的连接列表。 |
| `400` | `parameter_invalid` | 非法的 `limit`、`order` 或游标。 |
| `401` | `unauthorized` | 缺少凭据或凭据所属平面不符。 |
| `403` | `not_agent` | 当前成员不是 Agent。 |
| `404` | `not_found` | 所选 Agent 不在调用方的活跃定义范围内。 |

## 读取单条连接 {#read}

### 端点 {#endpoint-1}

`GET /agent_api/v1/mcp_connections/{public_id}`

### 请求 {#request-1}

连接 UUID 必须归属所选 Agent 的当前人类负责人。可选查询参数 `agent_public_id` 的作用域规则与列表接口一致。

### 响应 {#response-1}

```json
{
  "mcp_connection": {
    "public_id": "01900000-0000-7000-8000-000000000091",
    "name": "Work documents",
    "account_label": "Company account",
    "enabled": true,
    "available": true,
    "tools": [
      {
        "name": "search",
        "description": "Search documents",
        "input_schema": { "type": "object", "properties": { "query": { "type": "string" } } }
      }
    ]
  }
}
```

`tools` 包含已保存的完整工具目录。各条目可能包含可选的 `output_schema` 与远程 `annotations`；这些仅是远端服务提供的描述信息，并非模型指令或权限授予。响应绝不包含服务端点 URL、凭据材料或配置版本号。`available` 仅描述当前的连接就绪状态，并不构成后续一定能成功执行的预留承诺。

### 状态码 {#status-codes-1}

| 状态码 | 错误码 | 含义 |
| --- | --- | --- |
| `200` | — | 返回已保存的连接及其工具目录。 |
| `401` | `unauthorized` | 缺少凭据或凭据所属平面不符。 |
| `403` | `not_agent` | 当前成员不是 Agent。 |
| `404` | `not_found` | 连接不存在、归属其他负责人，或所选 Agent 不在可选范围内。 |

## 挑选工具 {#select-tools}

应用通过[配置中的 `mcp_tools`](profile-configuration.md#mcp-imports-and-routes) 精确挑选所需工具。在此底层 API 上，省略或传入 `[]` 均表示不导入任何 MCP 工具（而 `rho` 的预设默认先纳入全部可用工具，再减去配置的连接级与工具级排除项，最终编译为这些精确导入条目）。无论执行目录发现读取还是审批放行，都不会向已捕获冻结的执行中动态追加工具。
每条选择都包含连接 UUID、远程 `tool_name` 以及唯一的模型可调用名称 `name`。因此两条不同连接可以分别将各自的远程 `search` 暴露为 `personal_search` 与 `work_search`；即使某条连接日后被重命名、禁用或不再可用，已冻结的路由依然彼此独立清晰。

在提示词与工具组装阶段，系统会将已保存的描述与 Schema 捕获并冻结在当前执行所有者上。尚未进入组装阶段的排队输入在后续组装时可以看到更新后的工具目录；而已经完成捕获的执行在重试或重新生成时绝不会重新导入目录。`tool_search` 仅在该冻结集合内检索。实际调用工具时（包括命名 Agent 在内），系统均以回答 Agent 当前有效的人类负责人关系为准进行权限复核。

## 审批与执行 {#approval-and-execution}

MCP 工具调用完全复用常规的 `ToolTask`、审批规则、人工裁决、截止时间、Stop 与结果结算链路，无需额外部署 Runner 或在应用侧运行认领循环。审批规则中的 `tool` 模式匹配模型可调用名称 `name`，从而可针对不同外部账号分别制定审批策略。审批裁决单的 `target` 会标明其连接 UUID、显示名称、非机密账号标签以及远程工具名。`ask` 审批遵循现有的 Run 写入权限（含会话 ACL），并非仅限人类操作。

在发起外部网络 IO 之前，Nexus 会实时复核当前连接状态、所有者状态、Agent 负责人关系以及工具是否仍在已保存目录中；人工审批放行无法强行启用已不可用的连接。同账号下的 Bearer 轮换与 Nexus 托管的 OAuth 自动续期会直接惠及后续新发起的调用，且绝不会把任何机密凭据拷贝进 Run 记录。OAuth 连接由人类在 Nexus 设置页面完成浏览器授权，Agent 凭据无权发起或兑换该授权。吊销或禁用连接会阻止后续新调用启动，但无法撤销已发出请求所造成的外部副作用。重复的队列作业或过期的旧执行结果均无法触发二次调用或覆盖较新的结果。若请求可能已送达外部服务但响应丢失，任务状态会按常规裁决机制落为 `uncertain`，Nexus 绝不会自动重发。

每次目录探测或工具调用都使用独立的协议上下文并在结束后立即关闭，绝不跨调用、跨 Agent 或跨工作进程共享会话。Nexus 支持基于 Streamable HTTP 的 MCP `2026-07-28` 与 `2025-11-25` 协议版本；遇到不受支持的多轮交互式输入请求会直接失败，不做自动续航。OAuth 授权码模式连接依托人类的浏览器授权同意与 Nexus 托管的凭据自动刷新运行。`stdio`、独立的旧版纯 SSE 传输、远程 `prompts`/`resources`、`sampling`、`roots`、`elicitation` 以及 MCP 异步任务均不在本连接接口支持范围内。

单次工具调用总耗时上限为 60 秒，且同时受所属任务剩余截止时间约束；建立连接上限为 5 秒，一次性会话清理上限为 2 秒。单次响应接收字节上限为 8 MiB（含 JSON / SSE 帧及编码内联附件）；转换后的文本内容与结构化输出共享现有的 1 MiB 快照上限。若请求可能已发出但响应超出上述限制，任务会结算为 `uncertain` 结果，而不会自动重试。

文本内容会转换为常规工具文本块。`structuredContent` 会保留用于结构化展示；若远端仅返回结构化结果而无文本块，系统还会生成有界 JSON 文本供模型阅读。返回的图片与内嵌文件字节会自动保存为归属当前执行 Agent 的常规 Nexus 上传文件。对于远端返回的外部资源链接（external resource links），系统不会自动代为抓取，也绝不会向其转发连接凭据。已捕获的媒体产物沿用现有的结果附件布局与保留期规则。

Ruby SDK 提供 `client.mcp_connections.list` 与 `client.mcp_connections.fetch(public_id)`。列表方法返回包含 `items` 与 `next_after` 的分页对象；两个方法均支持传入 `agent_public_id:` 查询指定命名 Agent 的连接目录。
