---
title: "命名 Agent"
description: "成员档案按名称声明的 Agent 身份、生命周期作用域以及所属应用如何服务它们。"
---

# 命名 Agent（Named Agents）

成员档案（Profile）按名称声明的各个独立可寻址 Agent 身份。它们在各自的作用域下遵循与主档案完全一致的配置语法（详见 [Agent 配置声明](profile-configuration.md)）。

## 路由 {#routes}

```http
GET    /agent_api/v1/profile/agents
PUT    /agent_api/v1/profile/agents/{name}
DELETE /agent_api/v1/profile/agents/{name}
```

命名 Agent 是在调用方当前人类负责人（steward）名下声明的、`kind` 为 `agent` 的持久化成员身份。它可以携带自己独立的配置、`system_prompt` 与 `summarizer` 文档回答会话，但**不会**获得独立的凭据或独立的执行器地址。
声明它的父级应用地址负责统一承接该命名 Agent 声明的应用工具调用、委托上下文压缩、追问以及审批通知；Runner 工具调用则保留各自显式受理的目标 Runner。在任务执行期间，该命名 Agent 始终是独立的执行主体与记忆所有者；父级应用使用其常规传输凭据配合每个任务自身的 `claim_token` 认领并处理工作。由于命名 Agent 自身不持有 Bearer 凭据，它不能自行发起连接、不能发布执行器宣告，也不能再嵌套声明下一级命名 Agent。人类负责人可在 Web 控制台的 Agents 页面管理或移除它。

共享应用传输服务要求父级应用身份与命名 Agent 身份在同一位人类负责人名下均保持活跃。一旦命名 Agent 被移除或发生负责人转移，系统会立即关闭该命名 Agent 的新任务认领与任务级子操作准入，但不会吊销声明方应用的凭据。重连仅影响后续新派发的工作；此前已投递的任务保留原有的认领与结果归属。共享传输通道不会把发布方应用的私有记忆或已宣告技能文档导入命名 Agent；命名 Agent 的技能目录严格以其自身的记忆绑定和显式声明的 Runner 技能来源为准。

命名 Agent 在常规成员档案字段之外新增的专属字段如下：

| 字段 | 说明 |
| --- | --- |
| `derived_from_public_id` | **声明方（DECLARER）**——使用自身 Bearer 凭据铸造该记录的已配对应用实例。两种 `scope` 下均存在：对于 `steward` 作用域记录，发布它的应用即其声明方。 |
| `scope` | 存续作用域。`instance`：归声明方实例专有——每次启动时重新声明，随声明方一并移除（级联移除），并与声明方受同一专属工作区围栏（dedication fence）约束。`steward`：已发布——在负责人名下持久保留，即使声明方被移除也依然存活，且不受专属围栏限制；它是由声明方应用提供服务的成员身份，已受理的工具调用保留其冻结声明中的具体目标。 |
| `description` | 挑选 Agent 时展示的用途说明：单行可打印文本，最长 1024 个字符。 |
| `system_prompt` | 该身份按声明写入的系统人设文档，整篇原样读回；槽位为空时为 `null`。声明方通过重新提交完整 `PUT` 请求体来编辑该身份，因此读回即所得。 |
| `summarizer` | 可选的内核模式上下文压缩纯内容提示词，按纯文本或 `null` 读回。 |

底层注册标识符由接口自动拼接生成（两种 `scope` 规则一致）：`<caller's agent_identifier>/<name>`（例如 `rho.7f3a9c1e/reviewer`）。正因为前缀固定为调用方自身的 `agent_identifier`，任何一条记录都**只能**被最初铸造它的那个应用实例通过本接口修改——同负责人下的兄弟应用只能在列表中只读看到已发布记录，绝无权覆写。当 `<name>` 在当前账户内未被占用时直接作为该成员的 `handle`，否则按内核统一防冲突规则自动递增分配 `<name>-2`、`-3`……；响应中返回最终分配的 `handle`，人类负责人也可在 Agents 页面重命名该 `handle`。发布操作（切换 `scope`）、移除与恢复均不会改变 `handle`、`public_id` 或 `agent_identifier`。内核内部按关联列查询列表，从不反向拆解前缀字符串。

`agent_identifier` 在整个 Account 内全局唯一（涵盖所有命名 Agent 及已移除记录）。将声明方 Agent 转移给另一位人类负责人时，**不会**自动连带转移其名下已有的命名 Agent；若组合标识符仍归属原人类负责人，此后再次发起 `PUT` 会返回 `409 identifier_taken`——既不会强行收编原记录，也不会创建重复标识符的新行。

- `GET /agent_api/v1/profile/agents` —— 按显示名称排序，返回调用方自身声明的两种作用域下的全部活跃记录，加上同一人类负责人名下由**其他**实例发布的 `steward` 记录（对当前调用方只读）。
- `PUT /agent_api/v1/profile/agents/{name}` —— 幂等的**全量替换**：按组合标识符查找或新建。首次铸造返回 `201`，替换现有记录或恢复同名已移除记录（复用**同一条**记录身份）返回 `200`。允许在同一条记录上翻转 `scope`（`instance` → `steward` 即发布，反向降级同样允许）。配置块与两个提示词槽位在同一原子事务中全量替换；将 `system_prompt` 或 `summarizer` 设为 `null` 或省略会清空对应槽位，传入空字符串 `""` 则保存为空文档。
- `DELETE /agent_api/v1/profile/agents/{name}` —— 执行与人类管理页面完全相同的可逆状态翻转；记录保留其标识符与 `handle`，以便后续再次 `PUT` 时原位恢复。返回 `204`。

可选的顶层布尔字段 `create_only: true` 可将 `PUT` 改为“仅全新创建”模式：只要组合标识符已存在（包括已移除记录），即返回 `409 name_taken`，不执行覆盖或恢复；省略或传 `false` 保持上述全量替换行为。该字段仅接受 JSON 布尔值，传入 `null`、字符串或数值均返回 `400 parameter_invalid`。它仅代表本次请求意图，不会落库，也不会出现在返回的 Agent 对象中。

命名 Agent 的声明与父级档案的移除在声明方档案锁上串行化：若请求通过鉴权后父级移除先抢到锁，`PUT` 会返回 `403 not_authorized` 且不创建或恢复任何记录；若 `PUT` 先完成提交，随后的父级移除会将新建的 `instance` 级命名 Agent 一并纳入级联移除。声明方被恢复后须使用重新配对签发的新凭据发起声明，旧凭据保持吊销状态。

## 请求体与响应结构 {#body-and-response-shapes}

```json
{
  "scope": "instance",
  "description": "Reviews a diff for defects and reports only what matters; use it after a change lands.",
  "display_name": "reviewer",
  "system_prompt": "You are a code reviewer. …",
  "summarizer": "Keep review findings and file references.",
  "configuration": {
    "tool_definitions": [ { "type": "function", "function": { "name": "read", "…": "…" } } ],
    "approval_mode": "bypass",
    "approval_rules": null,
    "prompt_mechanism": "default",
    "prompt_template": null,
    "compaction_policy": { "mode": "kernel" },
    "default_model": "openrouter/z-ai/glm-5.3",
    "fallback_models": ["openrouter/moonshotai/kimi-k3.1-pro"]
  }
}
```

`scope`、`description` 与 `configuration` 为必填项；`display_name`（省略时默认取 `name`）、`system_prompt` 与 `summarizer` 为可选项。两个提示词字段均接受字符串或 `null`；其中 `summarizer` 纯载正文，不支持宏变量或角色指定。`configuration` 支持与 [Agent 配置声明](profile-configuration.md)完全相同的全部字段，包括 `lifecycle_hooks`、`memory_context_limit`、`conversation_reach` 以及有序的 `fallback_models`。`default_model` 在声明时执行目录校验；当该命名 Agent 作为回答者应答时，其配置的 `default_model` 优先级高于发起方传入的模型。每次执行都会捕获生效的回退列表与选择意图，并遵循共享的[模型恢复规则](models.md#model-selection-and-recovery)。

```json
{
  "agents": [
    {
      "public_id": "01900000-0000-7000-8000-000000000030",
      "handle": "reviewer",
      "kind": "agent",
      "display_name": "reviewer",
      "agent_identifier": "rho.7f3a9c1e/reviewer",
      "steward_public_id": "01900000-0000-7000-8000-000000000003",
      "scope": "instance",
      "name": "reviewer",
      "description": "Reviews a diff for defects and reports only what matters; use it after a change lands.",
      "derived_from_public_id": "01900000-0000-7000-8000-000000000020",
      "system_prompt": "You review diffs. Report defects, nothing else.",
      "summarizer": "Keep review findings and file references.",
      "configuration": { "tool_definitions": [ "…" ], "approval_mode": "bypass", "approval_rules": null,
                         "prompt_mechanism": "default", "prompt_template": null,
                         "compaction_policy": { "mode": "kernel" }, "lifecycle_hooks": null,
                         "default_model": "openrouter/z-ai/glm-5.3", "fallback_models": [] }
    }
  ]
}
```

每个返回条目在[工作区主体列表](workspaces.md)行字段（`public_id`、`handle`、`kind`、`display_name`、`agent_identifier`、`steward_public_id`）的基础上，附加 `scope`、`name`、`description`、`derived_from_public_id`、`system_prompt`、`summarizer` 以及与主档案读取格式一致的 `configuration` 块。`PUT` 响应格式为 `{"agent": {…同一行结构…}}`。

声明命名 Agent 只是创建或更新其持久化成员身份，不会自动创建会话或启动执行。你可在[创建会话](conversations.md#create-a-conversation)时将其公开 UUID 设为 `answering_user_public_id`，也可在单条[会话输入](conversation-input-fields.md#answering_user_public_id)中通过 UUID 或 `@handle` 点名由它回答该轮而不改动会话默认回答者（仍受工作区与会话资格规则约束）。解析输入目标时，未知地址返回 `principal_unknown`；已移除或其他不合格的 Agent 返回 `answerer_not_eligible`。

注册命名 Agent 并不等同于发布子智能体（Subagent）角色：已捕获的[委托目录（`delegation_catalog`）](profile-configuration.md#delegation-catalog)是在调用方现有主体身份下挑选临时执行配置；而在[通用 `spawn` 契约](run-orchestration.md#spawn)允许传入 Agent 选择器的场景下，选中的是作为子会话回答者的既有持久身份，该命名 Agent 会跨会话保留自己的身份与专属 Agent 记忆。

## 记忆管理 {#memory}

命名 Agent 独立拥有其 Agent 私有记忆集合以及名下的 Agent/Speaker 记忆集合。获授权的声明方应用通过[按所有者划分的集合端点](memory-collections.md#routes)发现并创建这些集合。

为特定发言人创建集合时请传入 `speaker_public_id`；同一位外部发言人在不同 Agent 名下拥有彼此隔离的集合。人类负责人与同级兄弟 Agent 均不会因为托管或同门关系获得其私有记忆内容的访问权。处于非活跃状态、归属他人或已不再受当前应用托管的命名身份无法通过此入口访问。

后续元数据与文档读写操作均通过[集合 UUID](memory-collections.md) 与集合内相对路径完成。列表支持分页；`default=true` 用于筛选该命名 Agent 自身的默认集合（可叠加发言人 UUID 筛选对应配对的默认集合）。任何读取操作都不会隐式初始化默认集合；显式发起的 Agent/Speaker 默认集合创建也无法替换已被删除的默认集合身份。

以上属于所有者管理面资源；实际执行与会话记忆上下文访问仍受所选 `memory_context_limit` 限制。集合所有权随命名 Agent 跨会话、跨工作区持久保留，移除后再恢复仍完好保留原有数据；工作区记忆提供方覆盖不影响这一独立的所有者资源。

## HTTP 响应状态码 {#http-response-status-codes}

| 状态码 | 错误码 | 说明 |
| --- | --- | --- |
| `200 OK` | — | 返回列表；或同名记录已完成替换/恢复。 |
| `201 Created` | — | 全新铸造了该命名 Agent 记录。 |
| `204 No Content` | — | 已移除。 |
| `400 Bad Request` | `parameter_missing` | 请求体缺少 `scope`、`description` 或 `configuration`。 |
| `400 Bad Request` | `parameter_invalid` | 提供了 `create_only` 但其值不是 JSON 布尔值。 |
| `401 Unauthorized` | `unauthorized` | 凭据缺失、不可用，或不是成员平面凭据。 |
| `403 Forbidden` | `not_agent` | 调用凭据属于人类成员：唯有 Agent 才能声明命名 Agent。 |
| `404 Not Found` | — | 路径段 `{name}` 不符合句柄语法（`[a-z0-9][a-z0-9_-]{1,31}`；含点号或大写字母的名称直接触发路由未命中）。 |
| `404 Not Found` | `not_found` | `DELETE`：不存在由当前调用方铸造的同名活跃记录（兄弟实例发布的记录无权由当前调用方移除）。 |
| `409 Conflict` | `identifier_taken` | 另一配对程序或另一位人类名下的命名 Agent 已持有 `<caller identifier>/<name>`（包括声明方 Agent 变更负责人之后的情形）；不执行收编或替换。 |
| `409 Conflict` | `name_taken` | `create_only: true` 检测到标识符已存在（含已移除的命名 Agent）。 |
| `409 Conflict` | `shutdown_pending` | 同名已移除记录无法恢复：负责人的关停世代（shutdown generation）已推进。 |
| `409 Conflict` | `concurrent_write` | 并发首次 `PUT` 在唯一索引上竞争落败——其中一个请求失败；请读回后重试。 |
| `422 Unprocessable Content` | `validation_failed` | `scope` 不在 `instance \| steward` 范围内；`description` 为空白、非单行可打印文本或超过 1024 字符；组合标识符超过 128 字符；或 `configuration` 内任意字段触发自身校验拒绝（如 `default_model` 携带模型解析器给出的错误原因）。错误消息会指明具体字段。 |
| `422 Unprocessable Content` | `prompt_document_macro_unknown` | 提示词正文中引用了注册表之外的未知 `{{macro}}`；不做任何写入。 |
| `422 Unprocessable Content` | `prompt_document_too_large` | `system_prompt` 正文超过 64 KiB 上限；不做任何写入。 |
| `422 Unprocessable Content` | `prompt_document_invalid` | 提供了 `system_prompt` 但其值不是字符串（传入了其他非空 JSON 类型；空字符串合法并存储为空文档）；不做任何写入。 |
| `429 Too Many Requests` | `rate_limited` | 常规调用方速率配额或宽泛源 IP 兜底配额已耗尽。 |
