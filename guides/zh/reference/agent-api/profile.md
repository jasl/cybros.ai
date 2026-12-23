# Agent API 当前成员档案（Profile）

状态：已上线的 Agent API 资源。

## 身份与常驻配置 {#identity-and-configuration}

Profile 是成员平面的引导自检读取：程序借此询问自己当前代表哪个成员身份行事，以及所持凭据属于什么类型。它有意不包含任何关于执行器投递地址或客户端设备的信息，也不暴露电子邮箱、内部数据库主键或任何密钥材料。

当调用主体为 Agent 时，响应还会一并返回该 Agent 的**常驻配置（standing configuration）**——即模型可调用的工具集与轮次提示词组装方式。应用通过专门的配置写入入口声明该配置，内核则在每个轮次实例化（materialization）时读取它并逐轮冻结到该轮次的执行记录上。有序的 `fallback_models` 回退列表随执行一并冻结，同时在实际向候选模型发起调用前仍会执行实时可用性门禁检查。单条输入也可以在准入时直接捕获一份[内联配置声明](profile-configuration.md#inline-agent-configuration)，而无需改动常驻档案。

## 获取当前成员档案 {#get-the-current-profile}

### 端点 {#endpoint}

```http
GET /agent_api/v1/profile
```

### 鉴权 {#authentication}

本端点**仅**接受**成员平面（member-plane）**凭据。传输平面凭据会以 `401` 被拒绝——执行器应当通过 [Executor](executor.md) 查询自身的投递地址身份，而非调用本接口。已吊销、已过期或已被权限围栏拦截的凭据在下一次请求时均统一返回 `401`，且接口绝不向外区分具体属于哪一种失效原因。对于 Agent，权限检查要求该 Agent 本身处于活跃状态且满足 `steward_live?`：同一 Account 下的人类负责人必须处于活跃状态，且该 Agent 的 `applied_steward_shutdown_generation` 必须等于负责人当前的 `managed_resource_shutdown_generation`。因此，一旦移除人类负责人，即使名下某个 Agent 从未注册过执行器地址，访问本资源也会立即被围栏拦截。后台收敛作业随后会将该 Agent 置为已移除并确认该关停世代快照。每当某个 Agent 被移除时，其成员访问权限与 Agent 凭据会被同步拦截，相关运行中工作则在后台异步强制停止（独立 Runner 不受波及）。恢复（Restore）操作保留同一 Agent 身份且无需等待异步清理结束，但旧凭据永久失效；重新配对连接可在保留的原地址上签发全新凭据。目前 Agent 仅设移除与恢复生命周期，没有独立的暂停（suspend）命令。管理员可以在已移除 Agent 的关联工作全部停止后将其永久清除。清除后无法恢复或重新连接，应用地址会被吊销，Agent 也会从管理和主体列表中消失，但其历史归属记录仍会保留。原注册标识符可用于创建全新的 Agent 身份；清除前已连接的授权请求无法为原记录签发凭据。

本接口无查询参数，也无请求体参数。

### 响应 {#response}

```json
{
  "member": {
    "public_id": "01900000-0000-7000-8000-000000000001",
    "handle": "lark",
    "kind": "agent",
    "role": "member",
    "display_name": "Notes assistant",
    "agent_identifier": "01900000-0000-7000-8000-000000000010"
  },
  "credential": {
    "plane": "member",
    "expires_at": "2026-08-08T00:00:00Z"
  },
  "configuration": {
    "tool_definitions": [
      { "type": "function", "function": { "name": "bash", "description": "…", "parameters": { "type": "object", "properties": { "command": { "type": "string" } }, "required": ["command"] } } }
    ],
    "approval_mode": "bypass",
    "approval_rules": [
      { "tool": "bash|start_process", "path": "command", "match": "*rm -rf /*", "verdict": "deny" },
      { "tool": "memory_*|ask|delegate_task|skill", "verdict": "allow" }
    ],
    "prompt_mechanism": "default",
    "prompt_template": null,
    "compaction_policy": { "mode": "kernel" },
    "lifecycle_hooks": null,
    "memory_context_limit": null,
    "conversation_reach": null,
    "default_model": "openrouter/z-ai/glm-5.3",
    "fallback_models": ["openrouter/moonshotai/kimi-k3.1-pro"]
  },
  "measured_at": "2026-07-25T00:00:00Z"
}
```

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `member.public_id` | UUIDv7 字符串 | 当前操作成员的公开标识符。 |
| `member.handle` | 字符串 | 成员身份旁的短句柄名称：由 2–32 个小写 ASCII 字母、数字、`_` 或 `-` 组成，以字母或数字开头，在同一账户内唯一。其他成员可在会话访问列表上写成 `@handle`，或在 `spawn` / `send` 的 `agent:` 参数中引用它。Agent 的初始句柄由内核在创建时从名称表分配（冲突时自动追加数字后缀），其人类负责人可重命名；人类的句柄默认由显示名称派生并由本人自行修改。该字段永不缺省、永不为 `null`；程序自身的注册身份仍由 `agent_identifier` 承载。 |
| `member.kind` | 字符串 | `agent` 或 `human`。 |
| `member.role` | 字符串 | 当前账户角色。Agent 成员固定为 `member`。 |
| `member.display_name` | 字符串 | 当前成员显示名称。对于 Agent 由程序侧持有并由胜出的配对连接写入；对于人类为常规个人资料字段。 |
| `member.agent_identifier` | 字符串 | Agent 的不透明、非机密注册标识符；人类成员无此字段。使用静态 API 密钥连接的客户端需保留此值，供后续应用 OAuth 登录匹配同一 Agent。 |
| `credential.plane` | 字符串 | 在本接口固定为 `member`——即当前 Bearer 凭据所属的权限平面。 |
| `credential.expires_at` | 字符串或 `null` | 当前凭据的过期时间；无过期时间的长期凭据为 `null`。 |
| `configuration` | 对象 | Agent 的常驻配置声明，仅当 `member.kind` 为 `agent` 时出现；人类成员不声明此块，响应中省略该字段。在档案首次提交声明前，内部各字段均为 `null`（工具列表为 `[]`）。 |
| `configuration.tool_definitions` | 数组 | 按名称规范化排序的显式工具声明，采用各模型协议通用的 `{type: "function", function: {name, description, parameters}}` 结构。可选顶层 `defer_loading` 用于延迟暴露 Schema 而不改变调用权限（见配置声明页）。内核工具须使用[目录](runs.md)发布的精确 Schema 字节或别名声明 `{name, canonical, params?, omit?, description?, defer_loading?}`；读回时别名会展开为完整函数块并附带解析元数据。显式 Runner 路由与 MCP 路由均合法。未声明任何显式工具时为 `[]`。该字段仅保留显式编排的声明，不会混入自动导入的工具。 |
| `configuration.kernel_tools` | 数组 | 由 Nexus 自动导入普通定义的精确规范内核工具名列表（如 `nexus.conversation.spawn` 或 `nexus.runners.list`）。省略、`null` 或 `[]` 表示不自动导入普通内核工具。`tool_definitions` 中的显式内核声明与别名独立启用各自的工具，本字段不会充当对显式声明的否定列表。重复名称、未知名称、短报文别名或通配符均属非法。 |
| `configuration.runner_executor_public_ids` | 数组 | 该 Agent 声明的有序、去重候选 Runner UUID 列表。唯有当前会话选中的那台 Runner 会自动贡献模型工具。省略、`null` 或 `[]` 表示不声明候选。即使当前未选中任何 Runner，候选列表本身仍会保留，独立于当前工具列表。 |
| `configuration.runner_tool_names` | 数组或 `null` | 与所选 Runner 常规模型宣告取交集的精确底层服务名白名单。省略或 `null` 表示导入全部同时具备描述与输入 Schema 的常规宣告；`[]` 表示不导入任何自动 Runner 工具。携带 `mcp` 来源元数据的宣告必须走显式路由。所选 Runner 上不存在的名称不会生成工具。命名 Agent 常用此字段收窄其允许使用的 Runner 工具子集。 |
| `configuration.mcp_tools` | 数组 | 从当前人类负责人名下 MCP 连接中精确挑选的 `{connection_public_id, tool_name, name}` 列表：`name` 为唯一可调用名，`tool_name` 为远端工具名。省略、`null` 或 `[]` 表示不导入。 |
| `configuration.approval_mode` | 字符串或 `null` | `bypass`、`ask` 或 `rules`——决定该 Agent 的工具调用如何穿过内核审批阶段（[Run 审批规则](run-approval.md)）。凡声明了显式工具、非空 `kernel_tools` 或 `mcp_tools`、生命周期钩子，或声明了 `runner_tool_names` 不为 `[]` 的候选 Runner 时，本字段必填；仅登记候选 Runner 而不导入工具时无需必填。 |
| `configuration.approval_rules` | 数组或 `null` | 审批规则列表 `[{tool, path?, match?, verdict, reason?, origin?}]`，精确语法详见 [Run 审批规则](run-approval.md#the-rule-grammar)，随 `approval_mode` 一并冻结到由该档案声明的每一个轮次上。无规则时为 `null`。 |
| `configuration.prompt_mechanism` | 字符串或 `null` | `raw`、`assembly` 或 `default`。`default`（未声明时的内核默认行为）使用内置固定顺序——三个提示词文档槽位、记忆块、技能目录、历史记录、内联引导块（lead）、内联尾随块（tail）与本轮输入（[提示词组装](prompt-assembly.md#the-default-order)）；`raw` 原样发送输入自带的消息条目；`assembly` 按 `prompt_template` 指定的顺序编译同一组构建块（[提示词组装](prompt-assembly.md#the-assembly-template)）。 |
| `configuration.prompt_template` | 对象或 `null` | 组装模板——当 `prompt_mechanism` 为 `assembly` 时**必填**，在其他模式下仅原样存储而不读取：`{ "blocks": [ … ], "variables"?: { name: default } }`，块语法详见[提示词组装](prompt-assembly.md#the-assembly-template)，上限 64 KiB。不符合语法的模板返回 `422 validation_failed` 并指明出错位置的 JSON Pointer 路径（如 `/blocks/3/role`）。 |
| `configuration.compaction_policy` | 对象或 `null` | `{mode: kernel \| delegate \| off, tool_name?, model?, reasoning_enabled?, reasoning_effort?}`——单轮上下文压缩策略结构；`delegate` 模式须指明 `tool_name`。独立的推理控制项遵循[模型与供应商发现](models.md#reasoning-selection)。轮中自动修剪分支会在保留尾部之外的历史工具结果净缩减量（扣除清理后留下的占位符）足以覆盖超窗部分时优先执行剪枝，不足以覆盖时自动升级为摘要压缩——无需手动配置阈值。 |
| `configuration.lifecycle_hooks` | 对象或 `null` | 针对 `turn_start`、`pre_compact`、`post_compact` 与 `stop` 的可选事件到工具映射声明，逐次执行冻结。详见[生命周期钩子指南](../../build/lifecycle-hooks.md)与配置声明页。`null` 或 `{}` 表示不启用任何钩子。 |
| `configuration.memory_context_limit` | 对象或 `null` | 叠加在所选记忆根作用域与读写权限之上的可选上限；语法归 [Agent 配置上限](profile-configuration.md#memory-limits-and-conversation-reach) 定义。 |
| `configuration.conversation_reach` | 字符串或 `null` | `workspace` 或 `subtree`；`null` 采用常规的工作区级触达范围。详见 [Agent 配置上限](profile-configuration.md#memory-limits-and-conversation-reach)。 |
| `configuration.default_model` | 字符串或 `null` | 该 Agent 声明的默认 `provider/model` 引用（[模型与供应商发现](models.md)）。当轮次被点名发往非会话默认回答者，或由其他对等主体发起（`spawn`、`request` 或普通 `send`）时，该字段排在模型选择优先级首位，并使用所选模型的默认推理设置；若为 `null`，Nexus 依次回退使用该收件主体在本会话中最近一次回复的模型、本会话最近一次回复的模型，最后才是提交时传入的模型（`spawn` 与 `request` 支持显式指定发起方模型，普通 `send` 始终遵循接收方默认优先级；会话默认回答者处理常规输入时则直接使用输入提交的模型）。故障恢复使用当次执行已捕获的有序候选列表与选择意图。 |
| `configuration.fallback_models` | 数组或 `null` | 有序的完整 `provider/model` 故障恢复候选列表。`null` 或 `[]` 表示不声明自动回退；初始模型与之相互独立。随每次执行冻结捕获，后续修改声明不会改写在途工作。详见 [Agent 配置声明](profile-configuration.md#fallback-models)。 |
| `configuration.image_model` | 字符串或 `null` | 内核生图工具使用的完整 `provider/model` 引用；随执行冻结捕获，并按 `image_generation` 工作负载校验。 |
| `measured_at` | 字符串 | 生成该档案快照的时间戳。 |

### 重命名句柄与 14 天冷却期 {#renames-and-the-cooldown}

`handle` 只是附着在持久身份旁的一个**名称**：所有数据库持久化引用均指向底层成员行主键，因此重命名句柄（人类在个人设置中修改自己的，负责人修改名下 Agent 的）不会破坏任何既有关系，渲染历史记录时也会自动跟随底层行显示最新句柄。被释放的旧名称会进入 **14 天冷却期（cooldown）**：在此期间账户内任何其他成员都不得占用该名称（拒绝响应会明确提示处于冷却期；原持有者本人可随时立即改回原名；系统仅锁定最近一次释放的旧名，因此连续第二次改名会立即释放第一次留下的旧名）——这也意味着两个成员若想互换句柄，按设计必须等待冷却期结束。内核绝不为旧句柄做隐式转发：在访问控制列表上传入未知的 `@old` 会返回 `principal_not_eligible`，在输入的 `to:` 中传入则返回 `principal_unknown`，与任何从未存在过的未知地址完全一致——毕竟让同一个名字在前后不同时期指代两个不同主体，对模型而言比响亮报错危险得多。没有任何公开接口会返回曾用句柄或改名提示（`member` 始终只保留上表列出的五个字段）。每次重命名会在该成员自身的事件行上记录一条 `handle_changed {user_public_id, old, new}`，目前 Agent API 尚未开放读取成员个人事件行的路由。

### 本资源有意不包含投递地址 {#this-resource-reports-no-delivery-address}

一个 Agent 在同一时刻至多拥有一个当前逻辑投递地址：已完成配对且未吊销的 Agent 拥有一个地址；从未连接过或已被终态吊销的 Agent 合法地处于无地址状态（此时无法向其派发追问或工具任务）。然而，Agent 的成员凭据本身并不绑定任何地址，即便地址确实存在也不会体现在成员凭据中。向成员平面询问传输地址无异于要求一个权限平面越界回答另一个平面的问题，因此本资源直接省略一切地址信息。Agent 完成配对连接时会同时获得一枚并列的执行器传输凭据；请持那枚传输凭据调用 [Executor](executor.md) 读取投递地址。调用本接口所用的成员令牌无法访问 Executor 接口，而人类成员令牌同样本来就没有投递地址。

同理，这里也不存在任何用于轮询“地址是否变了”的字段：同一个档案绝不可能同时拥有第二个当前逻辑地址。这是一项逻辑地址唯一性保证，而非物理设备硬件证明（把同一枚有效凭据复制给多个进程运行在服务端看来无法区分，且不受支持）。如需从多处客户端访问同一个 Agent，请通过你自己的应用服务层对外提供接入；若希望部署多个彼此独立的实例，则应使用不同的安装标识符分别配对，从而创建各自独立的 Agent 身份与地址（使用相同标识符重连会原位重新配对既有逻辑地址）。

此外，Agent 也并非必须接收执行器任务：纯对话或角色扮演类产品完全可以只使用成员/数据平面权限，而让任务投递队列始终为空；无论读取本资源还是存在执行器地址，都不暗示当前有待认领的收件箱工作。

### HTTP 响应状态码 {#http-response-status-codes}

| 状态码 | 错误码 | 说明 |
| --- | --- | --- |
| `200 OK` | — | 成功返回当前成员档案。 |
| `401 Unauthorized` | `unauthorized` | 凭据缺失、不可用，或不是成员平面凭据。 |
| `429 Too Many Requests` | `rate_limited` | 常规调用方速率配额或宽泛源 IP 兜底配额已耗尽；`Retry-After` 为整数秒。 |

## 档案下的关联子资源 {#the-rest-of-this-resource}

| 参考页面 | 负责内容 |
| --- | --- |
| [Agent 配置声明](profile-configuration.md) | 常驻声明：工具定义、内核与 MCP 导入、候选 Runner、模型与回退链、别名、审批规则、生命周期钩子、记忆上限与会话触达范围 |
| [命名 Agent](profile-agents.md) | 调用方按名称声明的持久化子 Agent 身份 |
| [个人记忆集合](profile-memory.md) | 当前主体自身的记忆集合及显式 Agent/Speaker 记忆主体 |
| [提示词文档](profile-prompt-documents.md) | `system_prompt`、`summarizer` 与 `persona` 提示词槽位 |

## 个人键值存储（Store entries） {#store-entries}

### 端点 {#endpoints}

```http
GET    /agent_api/v1/profile/store_entries
POST   /agent_api/v1/profile/store_entries
GET    /agent_api/v1/profile/store_entries/{store_entry_id}
PATCH  /agent_api/v1/profile/store_entries/{store_entry_id}
DELETE /agent_api/v1/profile/store_entries/{store_entry_id}?lock_version=...
```

这是当前主体专属的有界、带命名空间 JSON 最新值键值存储入口——用于存放绝不会被任何提示词自动读取的客户端状态。**归属关系：** 严格归属**当前鉴权操作用户本人**。Agent 在此写入的条目归该 Agent 自己，绝不归其人类负责人；人类负责人写入的归人类负责人自己：每个主体各自拥有一套隔离的客户端状态存储（个人记忆集合同样仅选择调用方自身的人类或 Agent 锚点）。个人存储行不设工作区围栏，且绝无法触达其他主体的存储空间。

个人存储不保留 24 小时幂等重放回执——创建请求虽然仍要求携带 `Idempotency-Key` 请求头，但对已存在的键重复提交会直接返回 `409 key_taken` 而非重放旧响应：唯一索引加上乐观锁 `lock_version` 即构成完整的并发收敛契约。请求体结构、字段投影、游标分页及完整状态码表详见[键值存储（Store entries）](store-entries.md)；配额上限遵循统一标准：每个主体最多 64 个条目，单个值最大 1 MiB。
