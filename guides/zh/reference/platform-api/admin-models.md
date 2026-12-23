# 管理员：模型与模型供应商

状态：已上线的 Platform API 资源。

这组路由供人类运维管理员查看模型可用性、启用或禁用供应商通道（provider lane）、编写连接定义与模型定义、控制单个模型的可见性与失效标记、测试模型连接，以及安装、轮换或清除供应商 API 密钥。它们与成员侧的模型发现接口共用同一套目录、策略命令、凭据命令与投影结构。配置变更对下一次成员读取以及现有的模型准入路径立即生效。

关于人类在浏览器中的操作流程，请参阅 [Nexus 中的模型设置](../../operate/models-and-providers.md)。浏览器界面中受 CSRF 保护的 HTML 表单调用相同的底层设置服务，但并不改变下方 JSON API 对变更操作强制要求 Bearer 凭据的规则。

## 认证 {#authentication}

所有路由均要求当前操作者为活跃的人类 `owner` 或管理员，并遵循 [Platform API 认证规则](../platform-api.md#authentication)。API Session Bearer 可通过 [Session 创建](session.md)获取；同时接受 `platform` 平面的访问令牌。非管理员的人类 Session 会收到 `403 administrator_required`。`member` 平面令牌与执行器令牌一律返回 `401 unauthorized`，即便其背后关联的人类成员本身是管理员也是如此。凭据吊销、成员移除或角色降级会在后续请求中立即生效。

浏览器 Session Cookie 仅允许用于 `GET` 与 `HEAD` 请求。所有写操作必须出示 Bearer 凭据；无效或平面错误的 `Authorization` 请求头绝不会回退使用浏览器 Cookie。Platform 凭据不授权执行任何 Agent API 操作（包括 `InferenceRequest`）：下文的管理端模型连接测试仅发送固定的小规模诊断请求，常规会话与模型执行仍归属成员平面。

## 读取模型列表 {#read-models}

```http
GET /api/v1/admin/models?workload=text_generation&available=true
```

返回 `200 {"models": [...]}`，其模型行结构、能力声明与定价字段与[成员模型发现](../agent-api/models.md#list-the-models-this-account-can-run)完全一致。`workload` 按工作负载类型过滤；`available=true` 仅返回当前可用的模型。省略过滤条件时返回按 `ref` 排序的完整账户生效目录，其中也包含当前不可用的模型。不可用模型的 `unavailable_reason` 字段指明首个拒绝原因：`provider_disabled`、`model_unavailable`、`model_hidden`、`missing_credential`、`reauthorization_required` 或 `credential_unusable`。Agent API 始终会过滤掉这些不可用行。独立的布尔值 `visible` 在模型被手动隐藏或被标记为无效时为 `false`；即使 `visible` 为 `true`，模型仍可能因为所属供应商已禁用或缺少可用凭据而处于不可用状态。

## 读取供应商通道 {#read-provider-lanes}

```http
GET /api/v1/admin/model_providers
GET /api/v1/admin/model_providers/{provider_id}
```

集合路由返回 `200 {"model_providers": [...]}`。单条路由返回 `200 {"model_provider": {...}, "configuration": {...}}`。两者均采用相同的[供应商行结构](../agent-api/models.md#list-the-provider-lanes)：

```json
{
  "model_provider": {
    "id": "openrouter",
    "display_name": null,
    "credentials": "api_key",
    "enabled": false,
    "lock_version": null,
    "configured": false,
    "material_kind": null,
    "reauthorization_required": false,
    "unavailable_until": null,
    "models": 12
  }
}
```

`enabled` 与 `configured` 彼此独立。`unavailable_until` 表示该供应商因限流或故障冷却而推迟准入的下限时间，并非启用状态或凭据事实。读取操作不发起任何上游供应商网络请求。没有任何 API 会返回凭据明文、掩码预览、密钥长度或指纹。

单条读取还会返回 `configuration`：其中 `definition` 为供应商连接声明，`source` 为 `catalog`、`override` 或 `custom`，`models` 则为每个模型条目列出 `model`、`definition`、`source` 与 `removed`。已移除的模型条目在此依然可见，以便管理员按需恢复。连接定义中绝不包含 API 密钥或 OAuth 凭据材料。

`configuration.model_definitions` 是当前已加载的、不含价格的共享模型定义映射表（以定义名称为键）。配置端可将这些名称作为 `inherit` 的可选目标。它属于部署级静态配置，而非可编辑的供应商设置；当某些已配置的模型引用了新版发布包中不再内置的旧共享定义时，已保存的定义也会一并包含在内，但当前文件定义始终优先。每个模型的 `definition` 保留其编写时的 `inherit` 引用与覆盖字段。读取响应会将扁平的能力字段归入 `capabilities` 下展示，而不会展开继承链或填充省略的默认值；数据库写入则原样保存提交的声明。

已配置的供应商通道会在现有的数据库配置记录中保留部署级供应商与模型定义。启用供应商通道、保存模型定义以及执行安装准备命令（`bin/rails db:prepare` 或显式运行 `bin/rails model_catalog:retain`）都会将当前目录事实保存入库。读取操作绝不会触发数据库写入或调用上游供应商。当前部署文件中的目录事实优先；已入库的快照则用于补齐后续部署目录中移除的旧条目。这类保留条目带有 `source: "catalog"`，并直接暴露其解析完毕的完整定义，不再依赖已被移除的共享定义。管理员编写的覆盖配置、移除记录、可见性与可用性设置在此基础上继续生效。入库保留的目录事实与供应商配置文档共享 2 MiB 总大小上限，且每个供应商最多保留 256 个模型与 256 个被引用的共享定义。目录保留并不保证上游供应商仍在提供该模型服务。

已移除的自定义供应商不会出现在集合列表中，但其策略记录与版本号仍可通过供应商 ID 直接寻址：单条读取会返回一个已禁用通道，其中 `configuration.definition: null` 且 `source: "removed"`。若要重新创建相同 ID 的供应商，请先读取该版本号。

## 编写供应商连接定义 {#author-a-provider-connection}

```http
PUT /api/v1/admin/model_providers/{provider_id}/definition
DELETE /api/v1/admin/model_providers/{provider_id}/definition
```

`PUT` 接受一份完整的供应商连接声明，语法与部署级供应商目录完全一致。例如：

```json
{
  "command": {
    "definition": {
      "display_name": "Local models",
      "base_url": "http://127.0.0.1:11434/v1",
      "api_format": "openai_compatible_chat",
      "credentials": "none"
    },
    "expected_lock_version": null
  }
}
```

允许使用全新的 `provider_id`，新建通道默认处于禁用状态。所选的凭据模式与协议适配器（`api_format`）必须是内核已支持的实现；声明本身不能定义新的可执行适配器或新的 OAuth 授权流程。API 密钥请通过下文独立的凭据路由设置。保存后无需重启进程，后续目录读取、模型选择、准入检查与实际执行即刻使用新定义。

`DELETE` 接受 `command: {expected_lock_version: ...}`。对于目录内置供应商，该操作会恢复当前部署目录或已保留目录中的原始定义；对于自定义供应商，则会移除连接声明并禁用保留下来的策略记录，但不会删除已存凭据或策略行本身。两个写操作均返回与单条供应商读取完全一致的响应封装。

## 编写模型定义 {#author-model-definitions}

```http
PUT /api/v1/admin/model_providers/{provider_id}/model_definition
DELETE /api/v1/admin/model_providers/{provider_id}/model_definition
POST /api/v1/admin/model_providers/{provider_id}/model_definition/reset
```

上述每条命令均接受 `model`（完整的 `provider/upstream-id` 引用）与 `expected_lock_version`。`PUT` 还额外接受 `definition`，采用部署目录的模型定义语法。由于模型 ID 中可能包含斜杠 `/`，模型引用始终放在请求体中传递，绝不拆入 URL 路径段。

`definition.inherit` 可选引用 `configuration.model_definitions` 中的某个共享定义名。例如：

```json
{
  "command": {
    "model": "local/qwen-flash",
    "definition": {
      "inherit": "qwen3.8-flash-next",
      "model_id": "Qwen/Qwen3.8-Flash-Next",
      "limits": {"combined_input_output_tokens": 32768}
    },
    "expected_lock_version": 3
  }
}
```

共享定义负责补齐省略的字段。编写的嵌套对象会递归合并，唯独 `limits` 会整体替换整个上下文窗口契约；数组与标量字段直接替换继承值；显式传入 `null` 保留该字段对 `null` 的特定语义，而非删除键。引用未知共享定义或合成后的模型定义校验失败时返回 `422 validation_failed`，且不落盘任何更改。价格字段在当前供应商的模型条目上仍为可选项，且绝不从共享定义继承。关于 YAML 语法与覆盖规则的完整说明，请参阅[共享模型定义](../../operate/model-definitions.md)。`PUT` 仍会整体替换当前供应商已保存的该模型条目，不会与上一次保存的供应商条目做增量合并。

部署 YAML 与本 API 共享完全一致的模型定义默认值，只需编写有差异的字段即可。`input_modalities` 默认为 `[]`（即除纯文本外不支持其他媒体输入）。`output_modalities` 跟随所选协议适配器的默认输出模态：文本生成与音频转写为 `[text]`，图像生成为 `[image]`，语音合成为 `[audio]`，向量嵌入为 `[embedding]`，结构化决策为 `[decision]`。`tool_calls`、`streaming` 与 `prompt_caching` 默认继承底层协议适配器的能力，模型可通过显式设为 `false` 禁用某项能力；推理（reasoning）支持则仍需显式声明。

模型可以声明 `token_counter`，用于本地输入词元估算、历史窗口裁剪与上下文压缩规划。省略时继承底层协议适配器的计数器；显式设为 `null` 则改用字节估算。受支持的三种计数器结构如下：

```json
{"kind":"huggingface","tokenizer_id":"Qwen/Qwen3.8-Flash-Next"}
```

```json
{"kind":"tiktoken","encoding":"o200k_base"}
```

```json
{"kind":"anchored","encoding":"o200k_base","safety_factor":"2.5"}
```

`huggingface` 加载本地已安装的分词器 JSON 文件；`tiktoken` 使用内置可用的编码表。两者的精确度仅针对传入的文本内容本身，不包含供应商侧的消息封装开销或多模态媒体。`anchored` 将底层编码表算出的文本词元数乘以声明的十进制安全系数（`safety_factor`）并向上取整，属于非精确估算，安全系数必须大于等于 `1`。Nexus 会在此基础上额外加上独立的消息结构预留余量；最终结算仍以上游供应商实际报告的用量为权威准绳。部署环境须在启动 Nexus 前通过 `nexus/bin/download-tokenizers` 准备好 Hugging Face 分词器文件，保存模型定义绝不会触发在线下载。分词器文件缺失或损坏会导致对应计数器不可用，系统绝不会静默降级为其他计数器。官方发布的 Nexus 镜像已预置内置目录所引用的全部分词器。

模型可声明 `wire_options: {prompt_format: qwen3_5}` 以启用受支持的单前导 `system` 指令布局：提示词编译器会将开头的 `system` 与 `developer` 指令合并，并将后续出现的指令在原位置改写为 `user` 消息发送。该转换会改变当次发送的指令优先级，但数据库中持久保存的消息仍保留原始角色；省略该配置则不做任何提示词转换。此项设置属于模型定义而非单次调用的生成参数，其适用范围与限制详见[提示词格式适配](../../operate/models-and-providers.md#prompt-format-adaptation)。

对于 `openai_compatible_chat` 协议，可在供应商或模型的 `wire_options` 中设置 `developer_role: system`，将 `developer` 指令就地作为 `system` 消息发送，同时保持内容与顺序不变，落盘消息也保留原始角色。省略、设为 `null` 或设为 `developer` 均保留 `developer` 角色；其他取值均属非法，且非 `null` 值仅允许在 `openai_compatible_chat` 下使用。

可选的 `model_identity` 字符串用于声明跨等价供应商路由共享的精确模型及版本标识。该字符串必须非空、首尾不含空白字符，且长度不超过 256 字节。仅当不同路由确实提供完全相同的具体模型与版本时才应填写相同值；内核绝不会根据模型名称或家族前缀自行推断等价关系。该字段用于支撑 Agent API 的[受模型约束的恢复策略](../agent-api/models.md#model-selection-and-recovery)。

生成参数描述符支持命名预设：

| 参数名 | `kind` | `default` | `minimum` | `maximum` | `allowed_values` |
| --- | --- | --- | --- | --- | --- |
| `max_output_tokens` | `integer` | `null` | `1` | `null` | `null` |
| `verbosity` | `string` | `low` | `null` | `null` | `[low, medium, high]` |

将受支持的参数声明为 `{}` 即可直接采用其预设，也可只填写需要覆盖的差异字段。例如，最大输出上限为 32,768 词元的模型只需声明：

```yaml
generation_parameters:
  max_output_tokens:
    maximum: 32768
```

其他受支持的生成参数必须显式声明 `kind`；省略的 `default`、`minimum`、`maximum` 与 `allowed_values` 默认均为 `null`。预设仅填充已声明的参数描述符，不会自动添加不受支持的参数或推断模型上限。省略整个 `generation_parameters` 时继承底层协议适配器的参数表；显式声明 `generation_parameters: {}` 则替换清空继承的参数表。结构化输出能力在支持它的协议上单独推导，可通过 `generation_parameters: {output_format: false}` 禁用该控制项。只要字段语法允许，显式传入的 `null`、`false` 与 `[]` 均保留其显式语义，唯有省略键名才会选用默认值。

`PUT` 替换对应模型定义，`DELETE` 写入一条移除记录，`reset` 则删除覆盖或移除记录以恢复当前目录或已保留目录的继承定义（若自定义模型在两处均无基础定义，`reset` 后该模型即消失）。这些操作均保留可见性设置以及同一供应商下的其他模型。成功后返回单条供应商读取封装（含最新配置与策略版本号）。

价格字段属于可选的支出估算配置。未配置价格或出现 `cost_unknown` 不会导致模型不可用，也不会阻止模型调用：上游报告的词元等用量依然照常记录，未知货币金额则留空。允许显式配置完整的零价格公式。传入的价格配置须通过十进制格式、非负性与计价公式校验；系统不对商业定价合理性做额外评估。

策略写入必须携带当前版本号，遇到并发冲突时返回 `409 stale_object` 且不会自动重试；声明校验失败返回 `422` 且不修改数据。保存模型定义不会自动启用供应商，也不会发起推理调用；已经启动的在途调用可按启动时的配置继续执行完毕。

## 发现上游模型 ID {#discover-upstream-model-ids}

```http
POST /api/v1/admin/model_providers/{provider_id}/model_discovery
```

```json
{ "command": { "expected_lock_version": 3 } }
```

调用前请先读取该供应商并提交观测到的 `lock_version`。`expected_lock_version` 为必填字段；当该供应商尚无策略行时请显式传入 `null`。非空版本号必须是 `0` 至 `2147483647` 之间的整数。缺少字段会在发起任何上游网络 IO 前直接返回 `400 parameter_missing`；版本号格式非法则返回 `400 parameter_invalid`。

系统会使用已保存的连接定义与已配置的凭据执行一次有界的上游模型目录拉取。只有在发现上限范围内成功拉取完全部分页，才视为获得了一份完整目录。随后系统按每个已配置模型的有效上游 ID（优先取模型声明中的 `model_id`，省略时取模型引用中供应商首个 `/` 之后的后缀）进行比对：未出现在上游目录中的模型会被标记为无效并对 Agent 隐藏；出现在目录中的模型则会清除其无效标记。如果成功拉取到的完整目录为空列表，所有已配置模型都会被标记为缺失。手动隐藏状态、模型定义、价格、凭据与供应商启用状态均保持不变。

策略更新仅在完整拉取成功后才执行，并在不跨网络 IO 持有数据库锁的前提下校验提交的版本号：若版本号已过期，直接返回 `409 stale_object`，既不写入结果也不重试。对于尚无策略行的供应商，若本次比对需要写入状态变更，系统会在 `null` 版本前置条件下创建一条处于禁用状态的策略记录。成功响应仅返回 `200 {"models": [{"id": "upstream/model", "display_name": null}]}`；在执行下一次编辑前，请重新读取该供应商以获取最新 `lock_version`。

模型发现不跟随 HTTP 重定向、不重试、不自动创建模型定义，也不发起推理请求，更不会自动推断模型能力、上下文窗口上限或价格。管理员仍可手动录入模型，并可通过下文的 `model_availability` 显式清除未在目录中列出的模型别名上的无效标记。

整次目录拉取的总超时上限为 20 秒，最多拉取 16 页、去重前最多 1,024 条模型记录、累计响应体最大 2 MiB。OAuth 凭据通道与 Codex 协议不支持上游目录发现。目录不受支持、缺少必需凭据、分页未拉取完整、响应超大或格式非法，以及上游请求失败时均返回 `422 validation_failed`，且保持现有配置不变；策略校验失败同样不会产生部分写入。常规的供应商与模型 `GET` 读取绝不会拉取上游目录。

## 启用或禁用供应商通道 {#enable-or-disable-a-lane}

```http
PUT /api/v1/admin/model_providers/{provider_id}/lane
```

```json
{ "command": { "enabled": true, "expected_lock_version": null } }
```

`enabled` 为 JSON 布尔值。`expected_lock_version` 回传供应商行当前的版本号；首次启用尚未创建策略行的通道时传 `null`（省略该字段同样视为 `null`）。非空版本号必须是 `0` 至 `2147483647` 之间的整数。成功返回 `200 {"model_provider": {...}}` 及最新版本号。版本号过期返回 `409 stale_object`；请先重新读取该通道，再决定是否重复提交变更。

若此前尚未因编写定义或移除模型创建过策略行，启用通道时会自动创建该记录。禁用通道会保留策略行及所有凭据材料；对尚无策略行的通道执行禁用会返回 `404 not_found`。

## 设置单个模型的可见性 {#set-one-model-s-visibility}

```http
PUT /api/v1/admin/model_providers/{provider_id}/model_visibility
```

```json
{
  "command": {
    "model": "openrouter/deepseek/deepseek-v4.1-flash-1017",
    "visible": false,
    "expected_lock_version": 3
  }
}
```

`model` 为指定供应商下的完整目录引用。`visible` 为 JSON 布尔值，设为 `true` 可恢复可见。该命令仅替换这一个模型的可见性，完整保留其他所有模型的设置。请求使用从供应商读取接口获取的当前 `lock_version`。成功返回 `200 {"model_provider": {...}}` 及最新版本号；版本冲突返回 `409 stale_object`。策略行存在后，重复提交相同布尔值不会递增版本号。

对于尚无策略行的供应商，传入 `null` 版本号会创建一条版本号为 `0` 且处于禁用状态的策略记录并保存所请求的可见性（包括初始请求即为 `visible: true` 的情形），期间不会创建或修改任何凭据。模型可见性可在启用供应商或配置凭据之前先行调整。未知模型或不属于当前路由供应商的模型引用返回 `404 not_found`；非布尔类型的 `visible` 返回 `400 parameter_invalid`。版本号语法遵循通道启用命令：省略视为 `null`；策略行已存在时传 `null` 或策略行不存在时传非空版本号均返回版本冲突；非法的非空版本号返回 `400 parameter_invalid`。超出供应商策略文档的共享容量上限（跨定义条目、隐藏模型与无效模型的去重模型引用总数最多 256 个，或规范化 JSON 最大 2 MiB）时返回 `422` 且不修改策略。

模型可见性对 Account 内的所有 Agent 全局生效。隐藏的模型仍保留在管理员目录中（显示 `visible: false` 与 `available: false`），但会从 Agent 模型发现结果中消失，并拒绝新的模型选择（包括显式指定模型引用及回退候选列表）。排队任务与供应商请求启动前也会重新校验该设置。已经启动的在途调用允许继续完成，隐藏模型不会取消在途调用或改变其用量结算。

隐藏模型会完整保留模型定义、价格、文件继承关系、数据库覆盖配置与凭据。恢复可见性不会自动启用供应商或安装密钥，仅解除该模型自身的手动隐藏限制，也不会清除独立的模型无效（invalid）标记。系统不设逐 Agent 粒度的模型可见性列表。

对应的运维 CLI 命令为 `cmctl model hide REF` 与 `cmctl model unhide REF`；它们会在变更前先读取供应商版本号，遇到版本冲突时直接报错而不自动重试。

## 标记模型无效或恢复有效 {#mark-a-model-invalid-or-restore-it}

```http
PUT /api/v1/admin/model_providers/{provider_id}/model_availability
```

```json
{
  "command": {
    "model": "openrouter/deepseek/deepseek-v4.1-flash-1017",
    "available": false,
    "expected_lock_version": 3
  }
}
```

`available: false` 将该已配置模型标记为无效；`true` 则清除该无效标记。此命令完整保留模型定义、定价、凭据以及任何独立的手动隐藏状态；恢复模型有效不会启用供应商、提供凭据或解除手动隐藏。该标记在 Account 全局生效，通过与模型可见性相同的发现、选择、准入及供应商启动检查链路落地；已经启动的在途请求可继续执行完毕。

管理员目录中仍保留被标记为无效的模型，其 `visible: false` 且 `available: false`；不可用原因显示为 `model_unavailable`（优先级排在 `provider_disabled` 之后、`model_hidden` 之前）。成员平面无法看到该模型。

该命令要求目标供应商已存在策略行，允许在供应商禁用状态下调用，成功返回 `200 {"model_provider": {...}}`。请求必须显式包含 `expected_lock_version` 字段（语法允许 `null`，但因策略行必须已存在，传入 `null` 会触发冲突）；非空版本号语法、幂等无操作行为、文档容量上限及拒绝条件均与可见性命令一致。`available` 必须是 JSON 布尔值。对应的运维 CLI 命令为 `cmctl model invalidate REF` 与 `cmctl model restore REF`。

## 测试单个模型的连接 {#test-one-model-s-connection}

```http
POST /api/v1/admin/model_providers/{provider_id}/model_test
```

```json
{
  "command": {
    "model": "openrouter/deepseek/deepseek-v4.1-flash-1017",
    "expected_lock_version": 3
  }
}
```

该命令使用已保存的连接定义、模型定义与凭据，发送一次与该模型工作负载类型相匹配的固定小规模推理探测请求。它不接受调用方自定义提示词、媒体、工具或生成参数。探测请求可能会产生上游供应商计费；该诊断用量不计入 Agent 用量统计。上游请求最长超时上限为 30 秒且不自动重试；建议客户端预留更宽裕的 HTTP 请求超时（例如 45 秒）。

只要诊断流程执行完毕（即使上游供应商拒绝请求或探测未能跑通），接口均返回 HTTP `200`：

```json
{
  "model_test": {
    "outcome": "succeeded",
    "duration_ms": 320,
    "http_status": 200,
    "availability_update": "noop"
  },
  "model_provider": { "id": "openrouter", "lock_version": 3 }
}
```

上方简写的 `model_provider` 在实际响应中为完整的供应商通道对象。若未收到上游 HTTP 状态码，则 `http_status` 为 `null`。系统绝不会返回或持久化任何模型生成内容、原始供应商错误报文或凭据材料。探测成功仅证明当次请求的连通性，并不证明模型声明的所有能力均正常，也不保证后续请求必然成功。

`outcome` 取值包括：`succeeded`、`not_found`、`provider_disabled`、`missing_credential`、`reauthorization_required`、`credential_unusable`、`model_plane_unavailable`、`test_input_unavailable`、`request_invalid`、`authentication_failed`、`quota_exceeded`、`rate_limited`、`model_not_found`、`provider_error`、`timed_out`、`connection_failed`、`invalid_response` 或 `request_rejected`。其中 `test_input_unavailable` 表示模型定义缺少执行固定工作负载探测所需的输入参数（例如语音合成未声明可用音色，或转写不支持 WAV 输入）。

探测成功会自动清除该模型的无效标记，同时保留手动隐藏设置。当诊断结果为 `model_not_found` 时，仅当上游返回明确无歧义的结构化下线错误码（`model_not_exist`、`model_retired` 或 `model_decommissioned`）时才会自动将该模型标记为无效；单纯的 HTTP 404 或泛化的上游 `model_not_found` 错误码可能仅代表当前账户无权访问，不足以触发无效标记。认证/权限失败、配额耗尽/速率限制、超时以及所有其他不确定的探测结果均保持原标记不变。上文独立的完整目录发现命令则按其自身的目录比对规则同步可用性。

状态更新在网络请求返回之后才执行，并在推理期间不持有数据库锁的前提下校验提交的策略版本号。当探测结果无需变更状态时，`availability_update` 为 `unchanged`；成功写入或幂等无需改写时为 `applied` 或 `noop`；被并发编辑抢先时为 `stale`；无法执行写入时为 `not_found` 或 `invalid`。`outcome` 为成功但 `availability_update` 为 `stale` 仍代表连通性探测本身成功，只是状态变更未落盘保存。客户端必须同时检查这两个字段，且绝不能自动重试可能产生费用的探测请求。响应中已携带最新供应商通道对象，如需继续发起显式配置变更，请先重新读取最新版本号。

未知模型或不属于指定供应商的引用会在发起探测前直接返回 `404 not_found`。`expected_lock_version` 必须显式提供且可为 `null`，非空版本号语法遵循通道启用命令；缺少必填字段会在发起任何上游 IO 前直接拒绝。供应商处于禁用状态或缺少凭据时无需发起推理即可直接产出对应的诊断 `outcome`。已隐藏或已标记无效的模型同样允许执行连接测试，以便在修复连接后顺畅恢复。该端点限制每位人类成员每 3 分钟最多执行 10 次测试，超限返回 HTTP `429`。对应的运维 CLI 命令为 `cmctl model test REF`。

## 安装或轮换 API 密钥 {#install-or-rotate-an-api-key}

```http
PUT /api/v1/admin/model_providers/{provider_id}/api_key
```

```json
{ "command": { "api_key": "sk-…" } }
```

成功返回不含密钥明文的 `200 {"model_provider": {...}}`。首次安装与后续轮换共用同一个动词：重复提交归一化后完全相同的密钥材料不会改变凭据代数（credential generation），提交新密钥则会推进凭据代数。每次成功保存密钥（包括再次保存同一枚密钥）都会一并启用该供应商通道；凭据写入与启用状态变更在同一事务内原子提交，并保留现有模型级别设置。空白密钥返回 `400 parameter_invalid` 且不改变通道可用性。凭据模式为 `oauth_tokens` 或 `none` 的供应商，或者当前已存凭据材料并非 API 密钥时，返回 `409 material_kind_conflict`。

## 清除 API 密钥 {#clear-an-api-key}

```http
DELETE /api/v1/admin/model_providers/{provider_id}/api_key
```

无请求体。成功返回 `200 {"model_provider": {...}}`，其中 `configured: false`。策略行本身及其 `enabled` 状态保持不变。当前未保存密钥时返回 `404 not_found`；非 API 密钥模式的通道或已存凭据材料类型不匹配时返回 `409 material_kind_conflict`。

## 错误与职责边界 {#errors-and-scope}

错误响应统一使用 Platform 的 `{ "error": { "code": "...", "message": "..." } }` 封装。未知供应商返回 `404 not_found`。缺少 `command` 根对象返回 `400 parameter_missing`；通道字段格式错误或空白密钥返回 `400 parameter_invalid`。当底层模型目录不可用时（包括读取请求），返回 `503 model_plane_unavailable` 而非空列表。

这组路由仅用于管理受支持的供应商连接与模型声明，不会动态创建协议适配器，也不会改变 Agent 自身的模型路由策略。固定模型连接测试仅供管理员诊断使用，并非通用推理执行端点。成员平面的 `/agent_api/v1/models` 与 `/agent_api/v1/model_providers` 路由始终保持只读；供应商写操作在成员平面没有任何别名入口。

订阅类 OAuth 凭据请使用[供应商授权](provider-authorization.md)接口管理，支持由人类管理员发起/继续授权、显式重新开始以及清除本地凭据。

```http
GET /api/v1/admin/account/cost_unit
PUT /api/v1/admin/account/cost_unit
```

对于通过常规浏览器流程初始化的 Account，`GET /api/v1/admin/account/cost_unit` 读取并返回 `200 {"account":{"cost_unit":"USD"}}`（或初始化时选定的其他货币单位）；尚未配置成本单位的高级自定义 Account 则返回 `null`。请在配置前先行读取：一旦存在已配置的成本单位，便无法替换。

携带 `{"account": {"cost_unit": "USD"}}` 调用 `PUT /api/v1/admin/account/cost_unit` 为一次性配置（configure-once）操作，共用完全相同的人类 `owner`/管理员权限边界：首次设置永久生效；以相同值重复提交视为已配置并返回 `200`；提交不同值则返回 `409 cost_unit_conflict`——系统绝不会篡改已经用于记账的货币单位。常规浏览器初始化流程默认将其配置为 `USD`，同时允许在创建首位 `owner` 时通过高级选项指定其他单位。当成本单位未设置时，模型调用仍可在成本未知的情况下正常运行；若模型定价单位与 Account 成本单位不一致，系统同样会将该次调用的成本记为未知，而不会自动执行汇率换算。本 API 不设默认单位。
