---
title: "Run 工具目录与别名"
description: "内核工具目录、向 Run 导入工具、Runner 环境发现、延迟加载工具搜索、工具结果信封、skill 工具以及内核命名注册表。"
---

# Run 工具目录与别名

模型在 Run 内部可以调用的工具：内核自带的工具、Runner 或工具提供方宣告的工具，以及它们返回结果所遵循的统一信封语法。具体某一轮实际向模型提供哪些工具由[工具组装与路由](tool-assembly.md)解析；本页定义工具目录本身及其底层规则。

## 路由 {#routes}

```http
GET /agent_api/v1/tools
```

## 内核工具目录 {#the-kernel-tool-catalog}

`GET /agent_api/v1/tools` 发布当前部署所运行的全部内核工具，每项结构为 `{canonical_name, name, effect_profile, definition, template}`。

编写者可以通过 `kernel_tools` 指定精确的规范名（`canonical_name`），交由 Nexus 自动导入其标准定义，也可以将目录条目的 `definition` 直接拼入显式的 `tools` 数组中。Agent 档案配置支持完全相同的导入语法。只读的[工具组装投影接口](tool-assembly.md)可在正式提交工作前预先解析拟议的工具声明与 Runner 选择。

显式声明未改名的标准内核工具时，必须原封不动使用目录发布的精确 Schema：注册表直接存储传输名而非动态推导，且工具块位于每一个缓存前缀的最前端；任何自行改写措辞的近似声明都会以 `kernel_tool_redefined` 拒绝。如需更换工具拼写或参数呈现方式，请使用受支持的紧凑别名（compact alias）机制。

数据库完整保留经授权的全量工具声明。在向模型供应商投影时，若同时声明了即时加载的 `tool_search` 与 `tool_call` 工具（[当前成员档案（Profile）](profile.md)），系统会省略标记了 `defer_loading: true` 的工具 Schema，并省略冻结技能目录为空的技能调用入口。`defer_loading` 注解不会影响内核 Schema 一致性比对。即时加载的技能目录会渲染进当前轮次的 `skills` 提示词块中，而延迟加载的技能仍可通过工具搜索按需发现。封存请求（sealed request）精确记录当轮实际发送给供应商的 Schema 列表。

### 未设别名时的标准渲染稿 {#the-un-aliased-render}

工具目录发布的所有描述文本均将其内部的工具名宏展开为内核自身的默认传输名。当 Agent 档案为某个内核工具声明了别名（[当前成员档案（Profile）](profile.md)中的 `tool_definitions` 条目）——即自定义工具名称与参数映射表——这便是用另一套字节呈现内核工具的唯一受支持方式：内核会在声明阶段用该档案自定义的别名重新渲染描述文本，而模型以别名发起的调用在底层仍按规范内核工具执行。

`template` 是带有未展开工具名宏（形如 `{{delegate_task}}`）的原始描述模板，标准 `definition` 正是将这些宏渲染为内核默认传输名后的产物。`template` 专为唯一一类读取方准备——模型适配包（SDK 中的 `CybrosAgent::ModelAdaptations`），其别名条目可携带 `recut: {anchor, replacement}`，在声明阶段针对该原始模板执行一次锚定替换：这样适配包无需复制整段内核提示词，一旦内核升级改写了某段正文，适配包的锚点会立即显式报错而非静默漂移。仅声明标准工具的普通客户端无需读取 `template`。契约包（`contracts/nexus/v1/tools.json`）仅收录了该路由返回的一个代表条目——`nexus.graph.delegate_task`（即 Ruby gem 中 `claude` 适配裁剪所锚定的模板），因此调整其他工具的描述文本无需重新生成契约快照。

### effect_profile {#effect-profile}

`effect_profile` 是供宿主读取的受信任元数据——包含 `kind`、`destructive`、`effect_scope`、`idempotency` 与 `reconciliation`——绝不会发往模型供应商线路。审批闸门读取的正是它：挂起任务行上冻结的副作用画像会随收件箱条目一并展示给审批人。

### 声明即启用 {#declaring-is-enabling}

在工具列表中声明某个内核工具，就是 Agent 启用该工具的全部动作；且务必从会话的第一轮起就保持声明一致：中途新增即时加载的工具 Schema 会改写缓存前缀最前端，导致其后的全部历史缓存失效。

`kernel_tools` 按精确规范名导入额外的标准工具定义；传 `null` 或 `[]` 则不导入任何项。它不会覆盖 `tools` 中已显式声明的内核定义或别名。若要禁用某项能力，只需在两处均不声明即可。Nexus 会在接受工作时一次性合并并渲染最终的工具声明。

## 向模型步骤导入工具 {#importing-tools-onto-a-model-step}

成员编写的模型步骤以及独立工具步骤的 `model_defaults` 均可使用 `kernel_tools`、`runner_executor_public_ids`、`runner_tool_names` 与 `mcp_tools`，语法与[Agent 配置声明](profile-configuration.md)完全一致。

`kernel_tools` 追加所选的标准规范工具定义，显式传入的 `tools` 保持独立声明。有序的 Runner UUID 列表声明候选环境：从默认 Runner 导入工具时，该 Run 选定的默认 Runner 必须位于该候选列表之内；未选定默认 Runner 时，候选列表仍可通过 `runners_list` 查询，但不会导入任何 Runner 工具。`runner_tool_names: null` 导入所选 Runner 宣告的全部模型工具 Schema，而 `[]` 则不导入任何工具。

`mcp_tools` 以 `{connection_public_id, tool_name, name}` 条目精确选择已保存的远端工具：分别对应连接 UUID、远端工具原名以及当前声明内唯一的可调用名称。传 `null` 或 `[]` 不导入任何项。当前操作 Agent 必须拥有该连接的使用授权且所选工具在连接所有者允许范围内。导入操作直接捕获已保存的 Schema 与连接路由，不会在准入时发起远端网络探测，详见 [MCP 工具导入与路由](profile-configuration.md#mcp-imports-and-routes)。

唯有准入阶段会读取当前的执行器服务宣告与已保存的 MCP 目录。任务落库后即冻结生成的工具定义、选定环境、候选 Runner 信息与技能目录；导入意图在此处即被消费完毕，不会作为第二套持久化配置留给后续轮次重复解析。不使用导入字段的传统显式 `tools` 写法仍保留其显式 Runner 或 MCP 路由，不会自动导入执行器宣告或 MCP 目录。

独立工具步骤自身的显式执行路由与其携带的 `model_defaults` 彼此独立：运行该父工具的执行器不会自动变成其下属子工具的默认目标。子操作直接继承冻结的上下文；子模型操作可以按可调用名称收窄 `tools`，但若试图传入任何工具导入字段，都会以 `context_not_authorable` 拒绝。

## Runner 环境发现 {#runner-environment-discovery}

`nexus.runners.list`（传输名 `runners_list`）是一个可选的保留内核工具。它接受 `{}` 并返回 `{current_runner_executor_public_id, runners}`。每个 Runner 条目包含 `runner_executor_public_id`、`display_name` 及其宣告的 `environment` 元数据。返回列表严格遵循 Agent 声明的候选顺序，并在准入时独立于导入工具冻结所有合资格候选。即使存在可用候选，当前的默认 Runner UUID 也可能为 `null`。

该工具返回的是准入时冻结的环境上下文，而非实时在线探测：它不会读取准入之后的档案修改或新服务宣告，也绝不会从显式工具路由反推候选列表。模型可将某个候选 UUID 传入 `spawn.default_runner_executor_public_id`，以便在目标环境中创建子会话工作；省略时继承发起方冻结的默认 Runner，显式传 `null` 则不绑定任何 Runner。`delegate_task` 分支与任务级子操作始终保持其继承的冻结环境；系统不提供供模型在当前会话中途切换默认 Runner 的工具。

## 工具搜索与延迟加载调用 {#tool-search-and-deferred-calls}

`nexus.tools.search`（传输名 `tool_search`）与 `nexus.tools.call`（传输名 `tool_call`）是保留内核工具。从第一轮起声明它们的目录定义，即可为延迟加载（deferred）的工具 Schema 提供跨所有模型供应商通用的稳定调用入口，无需依赖特定供应商私有的已加载工具状态。

`tool_search` 接受 `{query: string, limit?: integer}`——非空查询词，`limit` 范围 1–20，默认 5。它在当前执行已冻结的可调用名称、描述文本与路由元数据（包括 Runner UUID 与服务工具名，或 MCP 连接 UUID 与远端工具名）以及技能名称和描述中执行检索。精确命中某个可调用名称时直接返回该条目；否则返回同时包含全部查询词项的匹配项。

返回结构为 `{tools: [{name, definition, route?, skills}], truncated: boolean}`：

- `definition` 为完整的函数 Schema，包含与供应商投影一致的 `strict` 默认设置；
- `route`（存在时）包含声明的 Runner 目标或 MCP 连接路由（`kind`、`connection_public_id`、`tool_name`）；
- `skills` 包含带来源限定的冻结技能目录条目，每项含 `name`、`description`、`callable`、`source`、`executor_public_id`、`collection_public_id` 与 `document_public_id`。执行器宣告的技能文档带有执行器 UUID，集合与文档 UUID 为 `null`；内核记忆技能文档则带有集合与文档两个 UUID，执行器 UUID 为 `null`，且其 `source` 为选定的记忆绑定名。

搜索结果在输出体积上限内保持每份 Schema 完整不截断，因上限被省略的匹配项通过 `truncated: true` 标示。搜索绝不会动态新增未声明的工具，也不会读取准入之后才发布的执行器宣告。

`tool_call` 接受 `{name: string, input: object}`。`name` 必须是当前冻结声明中确切存在的可调用名称，不能是凭空猜测的其他 Runner 工具名。它通过既有的任务子操作降级与任务追加路径展开为一个普通子工具任务：别名参数映射、具体目标准入校验、审批门控与超时截止时间均按常规规则作用于该子任务——这层包装绝不是绕过审批的后门。其配对结果完整保留子工具的错误信封与产物捕获语义。应用侧的代码编排桥接器也可以直接调用搜索发现的同名可调用项。空白或已被收窄的工具声明绝不会通过搜索或代理调用获得额外权限。

## 结果信封 {#the-result-envelope}

等待任务解决入口与执行器结果提交入口（[执行器收件箱](executor-inbox.md)）共用同一个传输字段、同一套存储引擎与同一种语义。

### content {#content}

`content` 对应 MCP 规范的 `CallToolResult.content`：既可以是纯字符串，也可以是由两类内容块组成的数组——`{"type": "text", "text": "…"}` 与 `{"type": "resource_link", "uri": "nexus://uploads/<public_id>", "name": "…", "mimeType"?, "size"?, "title"?, "description"?}`。

裸字符串是最基础的等价形态且永久有效：它与单元素文本块落库生成的字节流完全一致——这一点至关重要，因为工具结果条目正是提示词缓存（prompt cache）的断点所在。空白结果（空字符串或仅含空白字符）不写入任何正文，模型读到空输出，保持一贯行为。

`resource_link` 指向提交结果的执行器自己预先暂存的捕获产物（[执行器宣告](executor.md#publish-a-capture)）：`uri` 采用内核唯一解析的 `nexus://uploads/<public_id>` 协议方案，`name` 为必填项（遵循 MCP `BaseMetadata`），其余可选字段经类型校验后原样存储。结果落库即绑定该上传记录，使捕获产物的生命周期与任务结果一致；拥有结果读取权限的调用方可通过 `GET /agent_api/v1/uploads/{public_id}/bytes`（[文件上传（Uploads）](uploads.md)）读取原始字节。

模型如何读取 `resource_link`：指向已绑定图片或 PDF 上传记录的链接——以服务端实测的 `content_type` 为准，而非链接上可选填的 `mimeType`——在当前模型支持该媒体类型时会作为一条纯附件消息追加在该轮最后一条工具结果之后，否则降级渲染为附件索引行。后续会话轮次在重放保留轮次时会一并携带这些附件，并按当轮所选模型与历史预算重新适配。非媒体类文件链接则按块顺序与普通文本块并列，在工具结果文本中渲染为标准的 MCP `resource_link` JSON，即便工具未返回任何文本块，模型依然能读到其 URI 与元数据。

引用不属于当前提交执行器自身暂存产物的上传 ID 会以 `422 unknown_result_upload` 整单拒绝（全有或全无），原挂起状态保持不变。拥有子操作的父工具在提交最终结果时，额外允许保留此前已绑定到该父工具封存子操作观测记录上的捕获产物。

### 闭合错误词表 {#the-closed-vocabulary}

| 拒绝响应 | 原因 |
| --- | --- |
| `422 unsupported_content_kind` | 格式合法但属于上述两类之外的其他内容块类型 |
| `422 invalid_content` | 不符合语法结构：其他 URI 协议方案、缺少 `name` 或字段类型错误 |
| `422 too_many_content_blocks` | 内容块数量超出单条消息体上限 |
| `422 result_unstorable` | 包含底层数据库无法存储的非法字节（如 NUL 字节） |

前三种语法类拒绝会保留原挂起状态不变；但工具调用遇到 `result_unstorable` 时则不然：系统在向 Runner 返回 `422` 拒绝报告的同时，会**立即关闭该挂起槽位**——将任务直接结算为 `failed`，写入 `error.key: result_unstorable`，并在 `error.detail` 中标明存储守卫的具体原因（`unsupported_text: the result's bytes cannot be stored`），使下一轮模型立即读到失败原因，无需白白干等认领截止时间耗尽。无法落库的结果本身就是一次失败的执行结果，不应继续占着挂起槽位；且类型化拒绝对于 Runner 而言是终局裁定，Runner 绝不会重复提交。而在人类交互的 `await` 解决入口上，同样的拒绝仍保留挂起状态，以便用户在界面上修正输入后重试。

### structured_content {#structured-content}

`structured_content` 对应 MCP 规范的 `structuredContent`：接受任意合法 JSON 值。显式传入的 `null` 与 `false` 会原样保留；省略该字段则表示无结构化值。它并列存储在文本旁侧，绝不会混入文本内部。

有必要明确区分谁会读到它：单任务详情读取始终会将其原样返回供客户端或 UI 消费，但它**绝不会发送给模型**——在模型传输线上工具结果始终是字符串，这与 MCP 规范自身的划分完全一致：`content` 给大模型读，`structuredContent` 给客户端程序读。

内核绝不会擅自将 `structured_content` 序列化塞进文本位置：仅返回结构化数据而不带 `content` 的工具调用交给模型的文本是 `""`，其 `output` 字段也是 `""`，绝不会暴露内部存储信封的 JSON。MCP 规范中“返回结构化内容的工具通常也应在 TextContent 块中返回序列化 JSON”的建议由 Runner 自行决定是否遵循——希望模型同时读到结构化数据的工具只需把文本一并放进 `content` 即可，模型读文本，客户端读结构，各司其职。

### result_type {#result-type}

`result_type` 会接受校验但不落库存储。省略时按规范默认视作 `"complete"`；传入任何其他值均会以 `422 invalid_result_type` 拒绝：该字段在规范中的唯一其他取值属于多轮工具响应（MRTR），当前系统未实现该机制，若假装接受只会误导调用方。

### 已结算任务的读取字段 {#what-a-settled-task-reads-back}

`GET …/tasks/{task_key}` 同时返回纯文本投影 `output`（保持兼容不变）、内容块数组 `content` 以及 `structured_content`。

另外两个字段仅供 UI 渲染使用：`title` 是折叠态演进记录行展示的单行摘要标题（例如读取的文件路径、执行的命令）；`metadata` 是对模型完全不可见的结构化渲染载体，供特定工具的前端组件消费，其中保留键 `checkpoint` 原样记录 Runner 在执行该调用前的本地环境快照（[执行器收件箱](executor-inbox.md)）。仅当执行器在提交结果时发送了这两个字段，单任务读取才会返回它们；两者绝不会被拼入发往模型的请求中——模型永远只看到工具输出本身。有了它们，前端就不必把所有工具调用都千篇一律地渲染成“调用了 X”加一团原始 JSON。

Runner 在何处发现待办工作、排他认领并提交结果，归属执行器平面的收件箱接口（[执行器收件箱](executor-inbox.md)）：按执行器隔离、横跨所属账户下所有活跃 Run，并在该执行器专属频道上推送 `work_available` 唤醒提示；持有成员平面凭据无法访问收件箱的任何接口。

## skill 工具 {#the-skill-tool}

Agent 从第一轮起即可声明的另一个内核工具，发布为 `Nexus::Tools::SKILL`（规范名 `nexus.skill.load`，传输名 `skill`；Agent 档案可为其配置别名——例如 Claude Code 风格的 `Skill({skill})` 将参数 `skill` 映射到 `name`）。

`skill({name})` 从当前轮次已冻结的技能目录中加载指定文档；技能目录根据 Schema 可见性通过提示词 `skills` 块或 `tool_search` 暴露给模型。Runner 侧技能文档使用已声明的可调用入口（如 `mac_skill`、`build_skill`），每个入口都带有指向目标 Runner 所服务 `skill` 工具的具体路由。由于每个目录条目都明确标识了所属可调用名与来源执行器 UUID，即便不同来源下存在同名技能文档也互不冲突。提示词组装时渲染为 `- callable / name [executor UUID]: description`（内核记忆技能省略 UUID）。加载结果作为普通工具结果正文返回文档内容，不会新增特殊的任务类型或任务图依赖边。

对于非 Runner 路由的技能可调用项，来源优先级由[记忆技能规则](conversation-memory.md#skills)定义：数据库技能文档仅取自当前执行实际生效的记忆绑定。准入阶段同样会冻结选定的来源：实际调用时严格读取准入锁定的来源，绝不会改读宿主当前的默认设置或其他同名文档。若选定来源不再提供该技能工具，派发会以 `tool_not_served` 失败；若加载时目标文档已不存在，则作为普通工具结果数据返回 `skill_unknown`。后续目录变更仅对之后新获准入的工作生效。`nexus.skill` 命名空间不支持工作区级的工具提供方覆盖。

## 内核命名注册表 {#the-kernel-s-naming-registry}

内核执行的每一个工具都拥有一个三段式规范名 `source.category.name`，其中第一段 `source` 标明执行该工具的权威主体：`nexus.*` 在内核服务端运行，`rho.*` 在 Agent 自己的进程中运行。

发往模型供应商时则统一使用简短的传输名（例如 `nexus.graph.delegate_task` → `delegate_task`），因为简短清晰的函数名能显著提升模型工具调用的准确率。传输名在注册表中显式存储而非靠规则动态拼接，确保已落在缓存前缀中的工具名绝不会因日后命名规则调整而漂移；模型发回的调用则通过别名索引反向解析回规范意图。

工具描述文本内部通过宏（如 `{{delegate_task}}`、`{{ask}}`、`{{memory_write}}`）引用其他内核工具：在公开目录中渲染为默认传输名，在配置了别名的 Agent 档案下则渲染为该档案自定义的拼写。描述文本中引用的 Runner 工具名（如 `read`、`grep`、`start_process`）则是固定字面量，与 rho 的标准声明对齐。

每个已生效的注册表条目都声明了一份完整的副作用画像 `{kind, destructive, effect_scope, idempotency, reconciliation}`——这是受信任的注册表元数据，用于驱动超时故障恢复分类以及审批路由。它不是安全隔离边界，也绝不会发往模型供应商线路：供应商看到的 Schema 永远只有 `name`、`description` 与 `parameters` 三项。

### 三种声明形态 {#the-three-declaration-shapes}

声明内核工具即是启用它：Agent 将 `delegate_task` 放入模型任务的 `tools` 中，模型即可调用。唯有一种声明会被直接拒绝——使用已注册的内核工具名，却传入了与公开目录字节不一致的自定义定义，系统返回 `kernel_tool_redefined`：因为这既不可能正常工作（模型读到的是一套说明，内核执行器跑的却是另一套逻辑），又会白白浪费一份描述虚假行为的独立缓存前缀。

别名条目（`{name, canonical, params?, omit?, description?}`，见[当前成员档案（Profile）](profile.md)）则是第三种合法声明形态：用 Agent 自定义的拼写包装一个真实内核工具，由内核结合该档案的命名集统一渲染。别名校验包含专属拒绝码：`alias_canonical_unknown`、`alias_name_reserved`、`duplicate_tool_name`、`alias_param_unknown`、`alias_invert_needs_boolean` 与 `alias_param_description_required`。单个模型轮次的 `tools` 同样接受这三种声明形态并存储相同的渲染结果；模型以别名发起的调用在落库时记在内核传输名（`tool_name`）名下、完成参数映射，并在旁侧的 `tool_alias` 字段保留当时调用的别名。

### 生效名称与保留命名空间 {#live-names-and-reserved-namespaces}

注册表中的每一个内核工具名都是已上线且可执行的：注册表绝不提前占位尚未实现执行器的空壳名称，确保任何客户端或 Runner 工具都不会与未来的过渡拼写发生冲突。`nexus.conversation.*` 家族（`spawn`、`send`、`request`、`links`、`status`、`cancel`、`session_read`、`session_search`）在这组传输名下受保留保护，且全部八个工具与 `nexus.memory.*` 的六个动作均已正式上线可用。

保留命名空间则是另一项约束：`nexus.graph`、`nexus.human`、`nexus.conversation`、`nexus.tools`、`nexus.runners`、`nexus.models`、`nexus.image` 与 `nexus.schedules` 这八大家族禁止任何外部执行器代内核提供服务——该规则在执行器服务宣告入口（[执行器宣告](executor.md)）强制生效。

客户端在日常调用中会直接感知到以下两条推论：

1. 任务追加入口拒绝任何 `tool_name` 为已注册内核工具名（无论填规范名还是传输名）的手工编写 `tool_task`，返回 `reserved_tool_name`。模型通过自身的工具调用触发这些内核工具，而客户端拥有完整的步骤语法来直接表达同等编排意图。
2. 模型若调用了当前轮次未声明的工具（哪怕是真实存在的内核工具），该调用会在诞生瞬间直接以 `unknown_tool` 失败，而不会挂起空等至超时。当前轮次冻结的工具声明是唯一的准入闸门：如果某轮通过会话输入的 `tool_names` 或分支收窄排除了 `delegate_task`，模型盲猜调用 `delegate_task` 就会像调用不存在的工具一样被当场拒绝；系统仍会生成该失败任务行以满足调用配对铁律，让后续延续轮次知晓被拒原因，且同一批次中其他合法的工具调用仍会照常执行，绝不会连累整轮失败。

### 内核工具不带外部收件人 {#kernel-tools-have-no-addressee}

`delegate_task`、`wait` 与 `ask` 等均为内核工具：Nexus 自身就是它们的执行器。它们绝不会出现在任何外部执行器的收件箱中——内核工具行不携带外部收件地址（`addressed_to`），任何执行器试图认领都会收到 `not_addressed_here`，因为一旦允许外部 Runner 认领内核工具，就相当于允许它伪造无人授权的任务图变更。内核工具与其他工具任务一样遵循同一套时钟与截止时间挂起机制，因此倘若内部求值作业意外丢失，也会像崩溃 Runner 遗留的任务一样通过统一的超时清扫器安全回收。
