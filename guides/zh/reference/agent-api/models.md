# Agent API 模型与模型供应商（Models and Model Providers）

状态：已上线的只读 Agent API 资源。

部署内置目录（deployment catalog）提供基础供应商与模型定义。人类管理员可通过 Nexus 设置界面及平台 API 新增或覆盖模型定义；保存后的变更无需重启服务即可立即对后续读取与调用生效。账户的模型可见性设置、失效标记、供应商启用状态及凭据就绪情况共同决定每个模型当前是否可用。任何通过成员平面鉴权的 Agent 均可在此发现当前账户可运行的模型，无需管理员角色，也没有按单个 Agent 划分的模型白名单。人类管理员通过[平台模型管理 API](../platform-api/admin-models.md) 管理相关配置。

## 列出当前账户可运行的模型 {#list-the-models-this-account-can-run}

### 端点 {#endpoint}

```http
GET /agent_api/v1/models
```

### 鉴权 {#authentication}

仅限成员平面凭据；传输平面凭据会以 `401` 被拒绝。

### 查询参数 {#query-parameters}

| 参数名 | 类型 | 含义 |
| --- | --- | --- |
| `workload` | 字符串 | 仅返回服务该工作负载的模型（`text_generation`、`image_generation`、`speech_generation`、`transcription`、`embedding`、`decision`）。 |

本端点始终**仅**返回当前可用的模型，不提供包含不可用模型的查询开关；管理员如需查看完整目录及不可用诊断原因，请使用 `GET /api/v1/admin/models`。返回空数组表示当前没有任何已配置模型处于可用状态。结果按 `ref` 字典序排列。

### 响应 {#response}

```json
{
  "models": [
    {
      "ref": "example/text",
      "provider": "example",
      "model_identity": null,
      "workload": "text_generation",
      "visible": true,
      "available": true,
      "unavailable_reason": null,
      "capabilities": {
        "tool_calls": true,
        "streaming": true,
        "prompt_caching": true,
        "input_modalities": ["text"],
        "output_modalities": ["text"],
        "reasoning_modes": [],
        "reasoning": {
          "supported": true,
          "default_enabled": false,
          "disable_supported": true,
          "efforts": ["low", "high"],
          "default_effort": "low"
        },
        "generation_parameters": {
          "max_output_tokens": {
            "kind": "integer",
            "default": null,
            "minimum": 1,
            "maximum": null,
            "allowed_values": null
          },
          "output_format": {
            "kind": "output_format",
            "default": null,
            "minimum": null,
            "maximum": null,
            "allowed_values": ["text", "json_object", "json_schema"]
          }
        },
        "service_tiers": ["default", "priority"],
        "limits": {
          "input_tokens": 64000,
          "effective_input_tokens": 48000
        }
      },
      "pricing": {
        "state": "priced",
        "unit": "USD",
        "input_per_mtok": "0.3",
        "output_per_mtok": "1.2"
      }
    }
  ]
}
```

`ref` 即任务 `model` 字段直接填写的完整引用字符串。

`model_identity` 是目录中可选声明的精确“模型+版本”身份标识，未声明时为 `null`。在 `model` 约束下，只有两个供应商路由具有相同且非空的 `model_identity` 时才允许跨供应商自动故障回退；显示名称、后缀或模型家族相似均不构成等价依据。详见[模型选择与故障恢复](#model-selection-and-recovery)。

能力描述符来自当前生效的账户目录以及与模型选择器共享的同一套已编译模型档案（含管理员保存的定义覆盖）。它们描述统一的语义请求控制项，不暴露底层供应商报文键名或适配器内部配置：

- `reasoning.supported` 表示该模型是否声明了推理能力。`default_enabled` 为其生效默认开关（不支持推理时为 `null`），`disable_supported` 表示传入关闭请求是否真正生效，`efforts` 列出支持的推理强度档位。`default_effort` 可为 `null` 且独立于开关控制。仅支持开关的模型其 `efforts` 为空数组；不支持推理的模型其 `supported: false`、`disable_supported: false`、`efforts` 为空且各默认值为 `null`。
- `generation_parameters` 将每个受支持的语义生成参数名映射为其描述符。`kind` 取值为 `integer`、`number`、`string` 或 `output_format`；`default`、`minimum`、`maximum` 与 `allowed_values` 始终存在且可为 `null`。`default` 为 `null` 表示 Nexus 不为该项注入默认值；上下界为 `null` 表示本地不做对应范围校验；`allowed_values` 为 `null` 表示该参数不是有限枚举；未出现在映射表中的参数即不受支持。`output_format` 列出语义格式类型，而非供应商专有载荷键名。
- 当 `generation_parameters` 中声明了 `prompt_cache_ttl` 时，可通过 `configuration` 传入字符串（例如 `{"configuration":{"prompt_cache_ttl":"12h"}}`）。请使用该模型 `allowed_values` 列出的值，不受支持的时长会在发起供应商 IO 前被拒绝；目录默认值为 `null` 时省略该字段即保持默认行为。内置的 OpenAI GPT-6 与 OpenRouter OpenAI 路由提供 `30m`（推荐）与 `12h`（12 小时缓存写入单价更高），底层在 Responses 与兼容 Chat 协议上映射为 `prompt_cache_options.ttl`；显式声明旧版 `24h` 选项的模型则改用 `prompt_cache_retention`；Codex 订阅路由使用自动缓存，不提供 TTL 控制项。原生 Anthropic 与 OpenRouter Claude 路由提供 `5m` 与 `1h`：主线请求默认采用 `1h`，其他带标记请求默认采用 `5m`；原生 API 使用逐块标记，OpenRouter 则发送单条请求级 `cache_control` 指示供应商自动推进缓存断点；上下文压缩摘要请求即使设置了缓存生命周期也会跳过缓存写入。
- `service_tiers` 列出模型声明的服务等级枚举；本列表本身不预选等级，调用时省略或传入 `default` 均保持供应商默认等级。
- `limits` 仅包含已知的生效上限字段，可能包括 `input_tokens`、`output_tokens`、`combined_input_output_tokens`、`effective_input_tokens`、`input_bytes`、`input_characters`、`audio_duration_seconds`、`result_count` 与 `embedding_dimensions`。其中 `effective_input_tokens` 是建议规划阈值，独立于硬性输入窗口或输入输出合并窗口。未知的上限直接省略，绝不填 `0`；生成参数范围也与这些容量上限相互独立。

#### 各模型行的推理强度与窗口规格 {#reasoning-effort-by-row}

OpenAI API 与 Codex 订阅路由提供 GPT-6.2 Astra、GPT-6.2 Sol 与 GPT-6.1 Terra。Nexus 默认选择 `medium` 推理强度；三款模型均支持 `low`、`medium`、`high`、`xhigh` 与 `max`，唯独 Terra 的 API 路由额外接受 `reasoning_enabled: false`。函数工具调用统一使用 Responses 协议。API 路由最大支持 922,000 输入 Token 与 128,000 输出 Token，并按 272,000 输入 Token 的长上下文计价阈值规划预算；Codex 订阅路由对 Astra 按 272,000 Token 规划，对 Sol 与 Terra 按 500,000 Token 规划。

直连 Anthropic 供应商内置四款 Claude 模型，全部支持 `low`、`medium`、`high`、`xhigh` 与 `max` 推理强度，Nexus 默认选择 `high`。每款模型均具备 1M Token 上下文窗口与 128K Token 输出上限。Haiku 支持 `reasoning_enabled: false`；Sonnet 原生的 `between_tools` 模式可关闭首轮前置推理，同时保留工具调用间隙的思考进度更新；Fable 与 Opus 始终使用自适应思考（adaptive thinking）。

| 直连 Anthropic 模型 | 可复用的同系历史签名思考块来源 | Anthropic Messages 工具选择模式 |
| --- | --- | --- |
| `anthropic/claude-fable-5-2` | 全部四款模型 | 自动（Automatic）或无（none） |
| `anthropic/claude-opus-5-5` | Opus、Sonnet、Haiku | 自动或无 |
| `anthropic/claude-sonnet-5-5` | Sonnet、Haiku | 自动或无 |
| `anthropic/claude-haiku-5-5` | Haiku | 自动、无、任意工具（any）或指定具名工具 |

在智能体轮次中，Nexus 交由模型自主选择工具，工具选择策略由内核统一管理（通过 Haiku 适配器强制调用工具时，回答会直接以该工具调用开头）。单次模型回复可包含多个并行工具调用，请将每条结果与其调用 ID 配对保留。在直连 Claude API 上，仅追加（append-only）的工具结果序列满 512 Token 起即可命中缓存前缀；中途切换模型后，可在接收方模型的用量回执中核查缓存读取命中量。参考外部文档：[Anthropic 保留思考块（Preserved thinking）](https://platform.claude.com/docs/en/build-with-claude/preserved-thinking)与[提示词缓存（Prompt caching）](https://platform.claude.com/docs/en/build-with-claude/prompt-caching)。

| 原生 Gemini 模型 | 支持的推理强度 | 默认值 |
| --- | --- | --- |
| `gemini/gemini-4-argon` | `low`, `medium`, `high` | `medium` |
| `gemini/gemini-4-carbon` | `low`, `medium`, `high` | `medium` |
| `gemini/gemini-4-hydrogen` | `low`, `medium`, `high`, `xhigh` | `high` |
| `gemini/gemini-4-neon` | `low`, `medium`, `high`, `xhigh` | `high` |

四款 Gemini 模型在输入、思考与输出间共享 1,048,576 Token 总窗口；Nexus 每轮流式消费单次 `GenerateContent` 响应，单次输出上限为 65,536 Token。Gemini 支持隐式重复前缀缓存：请保持系统指令、工具声明与历史消息稳定不变，仅在末尾追加新工具结果或用户输入。四款 Gemini 4 模型之间可无缝续接彼此带签名的历史记录；Google 按单次请求统计缓存命中，切换模型时可能需要由新模型重新建立前缀缓存。

内置的 OpenAI API、Gemini、DeepSeek、xAI 与 OpenRouter 文本模型均接受可选正整数 `max_output_tokens`：省略时不发送输出上限，保持供应商默认行为。OpenAI API Responses 要求最小值为 `16` Token，其余内置 API 行要求最小值为 `1`。目录中声明了 `maximum` 的会在模型选择阶段做本地校验；`maximum: null` 表示目录不设通用本地上限，由路由到的供应商自行裁决。Anthropic 保持其协议必填的默认输出上限；Codex 订阅文本模型会将 `max_output_tokens` 作为不支持的生成参数直接拒绝。输入上下文上限与建议规划阈值均独立于该输出控制项。

#### 多模态附件支持 {#attachments}

内置的 Codex 订阅文本模型（`gpt-6.2-astra`、`gpt-6.2-sol`、`gpt-6.1-terra`）支持 PNG、JPEG 与 WebP 图片附件。Nexus 在发送前会将图片最长边预处理缩放至 2048 像素以内（超尺寸图片自动等比缩小，原始上传文件完好保留）；这是本地预处理上限而非供应商接口限制。图像生成使用独立的 `image_generation` 工作负载：OpenAI API 提供 `gpt-image-2.6-sunburst` 与 `gpt-image-2.6-flare`；Codex 订阅生图工具在生成与编辑场景下统一使用 `codex_subscription/gpt-image-2`。Codex 订阅凭据不支持启用 OpenAI API 的语音转写或语音合成通道。

原生 PDF 输入对应受限于 `application/pdf` 的 `file` 输入模态，要求模型目录行显式声明该模态**且**底层传输协议支持传输 PDF 字节。OpenAI API Responses 与 Chat、Anthropic Messages 以及 Gemini GenerateContent 均配备了 PDF 适配器，但使用上述传输协议并不代表名下所有模型都自动支持 PDF。对于不支持原生 PDF 的模型，会话附件仍可通过文件读取工具访问；而在文本生成 `InferenceRequest` 中传入不受支持的 PDF 则会被直接拒绝。其他办公文档格式不属于原生模型输入模态。

#### 工具调用能力 {#tool-calls}

`capabilities.tool_calls` 是工具驱动型 Run 所依赖的布尔标志。它是传输协议层面的属性：目录行未显式声明时，所有文本传输通道均默认支持函数工具调用；`false` 是唯一的显式关闭声明。接口不再额外区分单次调用数能力——所有主流通道均支持在单次响应中返回多个工具调用；若某个智能体希望每次只调用一个工具，只需在其自有提示词中约束即可。

成员平面返回的所有行固定具有 `visible: true`、`available: true` 且 `unavailable_reason: null`。管理员端点采用相同的行结构，并额外保留不可用模型行及编排入口拒绝它们时的诊断原因。`available` 仅反映读取瞬间的配置与凭据就绪状态，不会向远端供应商发起实时密钥探活，也不保证后续请求必然成功。

模型可见性在 Account 全局维度通过管理员 API 管控：被隐藏的模型不会出现在此处，也无法在新工作中通过显式模型名或模型选择器选中；Agent 不具备可见性管理路由。管理员执行完整的上游模型目录同步时，会将上游目录中缺失的已配置模型标记为失效（invalid），并为仍在列出的模型清除失效标记（优先按生效上游 `model_id` 匹配，回退按去掉供应商前缀后的模型名匹配；完整的空目录会将全部已配置模型标为缺失，而拉取失败、不支持拉取或结果不完整则不做任何修改）。管理员也可通过平台 API 手动设置失效标记，或运行仅在有明确证据表明模型已不存在时才打标的连接测试。失效模型同样在此处隐藏并按相同规则拒绝新工作；管理员视图保留其定义与定价，并在供应商启用时报告 `model_unavailable`；清除失效标记不会解除管理员的手动隐藏。目录同步不会凭空创建新模型定义或能力描述，不确定的连接故障也不会改动现有失效标记。本页成员平面 `GET` 接口仅读取本地已保存状态，绝不发起供应商网络请求。

#### 定价信息 {#pricing}

`pricing.state` 取值为以下四者之一：`priced`（已给出费率）、`known_free_candidate`（完整计费公式精确为零）、`unmetered`（当前部署不计算该通道成本）或 `cost_unknown`（暂无法报价——最常见原因是账户尚未配置成本货币单位）。各项费率均为以账户成本单位计价、按每百万 Token 折算的十进制**字符串**，仅当状态为 `priced` 或 `known_free_candidate` 时才会出现。

定价估算属于可选配置，不影响模型可用性：未配置定价或处于 `cost_unknown` 的模型依然可以正常运行，供应商报告的 Token 用量照常记录，无法折算的金额字段保持缺省而非填零。

#### 目录尚未完成编译 {#an-uncompiled-catalog}

若服务端的模型目录从未成功完成编译，接口会返回 `503` 及 `model_plane_unavailable` 而非空数组：“当前没有可用模型”与“这台服务器无法告知你目录状态”是两类性质完全不同、修复手段也截然不同的问题。

## 模型选择与故障恢复 {#model-selection-and-recovery}

`model` 用于指定请求的初始模型路由及其推理控制项；独立的 `model_selection` 对象则用于记录**为什么**选择该路由，以及允许执行哪些自动替换。单凭传入 `model` 参数本身并不能证明这是用户的显式指定（哪怕其值恰好等于已保存的默认模型）——应用必须通过 `model_selection` 显式传递选择意图。

```json
{
  "model": { "model": "openai_api/gpt-6.2-sol" },
  "model_selection": {
    "source": "explicit",
    "model": "openai_api/gpt-6.2-sol",
    "constraint": "route",
    "alternatives": ["anthropic/claude-sonnet-5-5"]
  },
  "fallback_models": ["anthropic/claude-sonnet-5-5"]
}
```

| 意图字段 | 含义 |
| --- | --- |
| `source` | `default`、`inherited` 或 `explicit`。 |
| `model` | 完整的初始 `provider/model` 引用，最长 193 个字符。 |
| `constraint` | `any`、`model`、`provider` 或 `route`。 |
| `alternatives` | 作为约束例外而显式放行的完整路由列表；默认为 `[]`。 |

`any` 允许遍历声明的所有合格候选路由。`model` 要求保持完全相同的精确模型与版本——唯有当两个目录条目具有相同且非空的 `model_identity` 时才允许跨供应商切换；显示名称、模型家族、别名或引用后缀相同均不构成等价。`provider` 锁定初始供应商，但允许切换该供应商下的其他模型。`route` 同时锁定供应商与精确模型身份。在 `alternatives` 中点名某个备选路由仅单独授权该路由本身：既不会放宽对其他候选的约束，也不会自动把该路由插入 `fallback_models` 列表。

省略 `model_selection` 时，解析出的初始模型默认按 `source: default, constraint: any` 处理。若要严格保留用户显式指定的路由，请发送 `source: explicit, constraint: route`；若允许切换到另一供应商上的已知等价模型，请使用 `constraint: model`。传入 `fallback_models: []` 会彻底禁用自动故障回退（即使 `alternatives` 中授权了例外路由也不回退）；但初始路由自身的常规有界重试独立于此，不受影响。

会话输入的创建/更新、上下文估算与重新生成均接受 `model_selection` 与 `fallback_models`；`InferenceRequest` 的创建/输入估算、独立 Run 创建及编排模型步骤同样接受这两个字段。`fallback_models` 是有序数组，传入后会整表替换继承的回退列表；省略或传 `null` 时沿用所选声明的列表（对于 `InferenceRequest` 则沿用创建方 Agent 捕获的常驻列表，无常驻列表时为 `[]`）；显式传入 `[]` 禁用自动回退。单条引用长度及整个数组的字节上限与 [Agent 配置声明](profile-configuration.md#fallback-models) 完全一致。

### 已捕获意图与实时可用性跳过 {#captured-intent-and-live-availability}

工作一旦受理，即永久保留其初始路由、选择意图与生效的有序候选列表；此后修改成员档案或预设不会改写已受理的恢复链。每次挑选候选及实际发起请求前，Nexus 都会实时检查当前目录、供应商配置与授权门禁：遇到未知或已禁用的供应商/模型、已隐藏模型、缺少凭据、需要重新授权或凭据不可用的候选时，系统会直接跳过而不发起任何供应商 IO。可用性跳过既不计作失败尝试、不生成用量回执、不消耗重试配额，也不会启动后台轮询等待配置恢复。若所有符合约束且当前可用的候选均已耗尽，系统会如实返回选择或执行失败，绝不擅自猜测未获准的替代路由。

### 有界故障恢复 {#bounded-recovery}

遇到供应商分类器拒答时可直接推进至下一候选；遇到可重试的网络传输错误、流中断、超时及特定类型的服务端故障时，会先消耗当前路由现有的有界重试预算，耗尽后以 `provider_transient_exhausted` 推进至下一候选（若每次尝试均为过载，则保留 `provider_overloaded`）。速率限制（429）在当前预算内维持原有的冷却期与 `Retry-After` 等待重试逻辑。文本生成请求在单个路由上最多执行 3 次真实调用尝试；可用性跳过不计入尝试次数。

每个解析后的具体路由在整条自动恢复链中至多进入一次。已捕获的有限候选列表与原有的执行截止时间共同构成整条恢复链的硬边界；切换候选或进程重启均不会重置该截止时间，任务也无法自行编排额外的重试次数。人工或调用方发起的显式任务重试（explicit task retry）可在当前模型或符合已捕获约束的替换模型上创建一次全新的有界调用（哪怕该路由此前曾被拒答或耗尽重试）；但历史记录依然保留：此前已消耗过的路由仍排除在后续自动回退之外，且已捕获列表与原执行截止时间保持不变。

内容保护拦截（`finish_quality: blocked`）、生成异常终止、真实的供应商鉴权/请求参数错误以及未知错误均直接进入终态，不授权自动切换模型。Stop 与取消指令始终具有终局效力；在发起供应商请求前即已超过截止时间的执行，绝不会借由切换下一候选而复活。

故障恢复仅替换失败的那一步模型请求，此前已完成的工具调用及其已受理结果全部完好保留：Run 中的模型任务退回 `waiting` 重新调度；无工具直接回复会创建一个 `source: fallback` 的同级候选回答；`InferenceRequest` 则启动其下一次执行。现有的 `model_change` 字段会如实记录路由切换及原因，任务、轮次或运行事件上的 `model_skips: [{model, reason}]`（若存在）会记录被跳过的候选及原因，累计用量汇总跨整条恢复链的全部真实尝试。内核结果回执邮件（kernel result mail）严格沿用源执行捕获的回退列表与约束，不会额外切换到接收方当前的默认模型。

## 推理控制选择 {#reasoning-selection}

文本模型选择支持两个相互独立的控制项：

```json
{"model": "provider/model", "reasoning_enabled": false, "reasoning_effort": "low"}
```

`reasoning_enabled` 为可空布尔值。创建时省略或传 `null` 将采用模型声明的默认开关（支持推理的模型除非目录显式声明默认关闭，否则均默认开启）。传入 `false` 请求关闭推理；若所选模型不支持关闭推理，Nexus 会忽略该关闭请求，实际生效状态仍保持开启。未声明推理能力的模型不存在生效的推理选择。

`reasoning_effort` 从该模型支持的档位词表中选择推理强度；省略或传 `null` 采用模型声明的默认强度。它**不能**用于开启或关闭推理——尤其要注意，`none` 不是公开协议中关闭推理的合法拼写，关闭推理请使用 `reasoning_enabled: false`。有的模型仅支持推理开关而不设强度档位；传入模型不支持的强度值会直接以 `unsupported_reasoning_effort` 拒绝（即便同时请求了 `reasoning_enabled: false` 亦是如此）。

在更新排队输入或重试任务时，可以只单独提交某个控制项（例如 `{"model": {"reasoning_enabled": false}}`）而保留当前模型不变：模型未变时，省略或为 `null` 的控制项沿用原有设定值；若同时指定了不同的新模型，则省略或为 `null` 的控制项从新模型的目录默认值重新起算。重新生成（regeneration）遵循完全相同的选择规则。

排队中的输入、定时调度与未执行的模型任务原样保存调用者的请求意图；一旦完成模型选择解析，`InferenceRequest`、输入估算、模型调用（invocation）及回复候选（reply variant）上的 `model` 投影均报告**实际生效**的 `reasoning_enabled` 与 `reasoning_effort`（例如定时任务可保留禁用推理的原始请求，而在不支持关闭推理的模型上，其产出的回复候选会如实报告 `reasoning_enabled: true`）。历史推理块重放属于另一项独立控制。

模型选择器（selector）在其内部候选上自行声明上述推理控制项；调用方在选用模型选择器时不得在外部覆盖它们，否则显式传入强度或开关会分别以 `unexpected_reasoning_effort` 或 `unexpected_reasoning_enabled` 拒绝。非文本工作负载传入这两个控制项也会返回相同的对应错误。

## 列出模型供应商通道 {#list-the-provider-lanes}

### 端点 {#endpoint-1}

```http
GET /agent_api/v1/model_providers
```

### 响应 {#response-1}

```json
{
  "model_providers": [
    {
      "id": "openrouter",
      "display_name": null,
      "credentials": "api_key",
      "enabled": true,
      "lock_version": 3,
      "configured": true,
      "material_kind": "api_key",
      "reauthorization_required": false,
      "unavailable_until": null,
      "models": 12
    }
  ]
}
```

`credentials` 说明该供应商通道的鉴权方式：`api_key`、`oauth_tokens`，或无需任何密钥即可运行的 `none`（此类通道因此始终处于 `configured: true`）。

`display_name` 是运维人员配置的可选显示标签；`id` 则是模型引用与配置命令中使用的稳定供应商标识符。

`unavailable_until` 直接反映供应商自己的时钟：当该通道最近一次返回带 `Retry-After` 的过载响应时，这里记录响应头指明的时间点（ISO 8601 UTC）；一旦该时间已过或从未收到过该响应头则为 `null`。它仅表示**延迟等待窗口**而非通道失效——排在该通道上的工作等待该时刻到达后即会继续运行；决定通道能否运行的始终是 `enabled` 与 `configured`。该值直接取自响应头，绝非本地推算。

`models` 统计该通道下已配置的模型引用总数（内置目录条目加上自定义覆盖条目，扣除已移除墓碑条目）。它不保证其中每条定义都合法或当前可用；判断哪些模型可运行始终以 `GET /agent_api/v1/models` 列表为准。

`lock_version` 是管理员执行设置变更命令（包括上游目录同步）时必须回传的乐观锁版本号。从未被修改过的通道其值为 `null`；首次启用通道或保存供应商/模型定义会创建对应的策略行（首次交互式移除模型会创建承载该墓碑的禁用策略行；完整的上游目录同步在需要保存失效标记时也会创建禁用策略行）。

**此处绝不以任何形式暴露任何密钥材料**：没有前后缀预览、没有长度、也没有哈希指纹；调用方唯一能获知的只有布尔值 `configured`。

## 管理边界 {#administration}

成员平面不提供任何供应商或模型变更路由。供应商连接、模型定义、可见性开关、失效标记、连接测试、供应商启停以及 API 密钥的安装、轮换与移除，全部专属于人类管理员权限下的[平台模型管理 API](../platform-api/admin-models.md)。成员凭据或执行器凭据即使其所属人类所有者本身是管理员，也绝无权通过该管理 API 的鉴权。

管理员在平台支持范围内选择传输适配器并可按需配置参考单价；这些管理写入不会创建新的底层协议适配器，也不会改动由 Agent 自主掌控的模型路由策略。
