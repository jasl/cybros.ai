# 模型与供应商配置

模型访问在 Nexus 中是全账户（Account）范围的设置。所有者（Owner）与管理员负责配置供应商和模型；Agent 则发现当前可用的模型，并由各自的应用自行选择。浏览器管理入口位于 **Administration → Model providers**（`/admin/model_providers`）与 **Administration → Cost unit**（`/admin/cost_unit`）；[cmctl](cmctl.md) 与 [Platform API](../reference/platform-api.md) 提供完全一致的操作。

## 配置首个可用供应商 {#first-usable-provider}

首次启动后，**Overview** 会提供 **Connect an Agent** 与 **Create Workspace** 入口。在尚未配置任何可用文本模型时，管理员还会看到 **Configure model providers**。

1. **Cost unit** 显示创建首个所有者时配置的计费单位（通常为 USD）。它用于启用成本估算，创建后不可修改；未设置计费单位不会阻止模型调用。
2. 打开一个供应商。对于无需凭据的供应商，打开 **Provider availability** 开关。
3. 对于使用 API 密钥的供应商，在**提供商连接**下展开**添加 API 密钥**。输入密钥后点击**保存**即可启用供应商。若使用 Codex 订阅访问，请完成下方的授权流程。
4. 在 **Models** 下使用每个模型的可见性开关，选择是否向 Agent 显示该模型。模型除了设为可见外，还必须所属供应商已启用且凭据可用，Agent 才能选用它。
5. 打开模型行的 **⋮** 操作菜单，选择 **测试**，再运行连接测试。这会使用已保存的凭据发送一次固定探测请求，可能会产生费用。仅保存配置本身不会发起任何调用。

修改 Nexus 配置不会自动更改 Agent 自身的默认模型；请在 Agent 端选择该模型并发送一次真实请求完成验证。

### 在 rho 中配置 {#from-rho}

rho 的浏览器界面在自身 Settings 旁提供了一个 **Nexus** 页面，具备与上述管理页相同的全部操作，并将所有供应商及其下属模型平铺展示：新增供应商或编辑连接、启用或禁用供应商、在卡片输入框中保存/轮换/移除 API Key、自动发现模型 ID、新增或编辑模型、面向所有 Agent 显示或隐藏某个模型、清除无效标记、删除模型后重新配置，以及运行模型连接测试。这些操作均以当前已登录人类的 Nexus 会话执行（需为所有者或管理员；若页面仅通过 rho 解锁密码进入，会先提示使用 Nexus 登录），且并非 rho 私有设置——它们全部是全账户配置。订阅授权、成员管理与预算仍保留在 Nexus 原生页面中，该页面提供直达链接。

## 密钥、启用状态与可见性 {#keys-enablement-and-visibility}

- 密钥是**只写**的。Nexus 仅显示是否已配置密钥。展开**编辑 API 密钥**，输入新密钥后点击**更新**，或点击**移除**删除凭据。更新密钥会启用供应商。移除密钥会保留原有的启用设置。
- **Disabled** 会使供应商停止承接新工作，同时保留其凭据与模型配置；若存在待完成的订阅登录流程，也会一并取消。
- **Hidden** 会将模型移出 Agent 可用范围：该模型会从 Agent 模型发现结果中消失，新调用也会被拒绝，但模型定义与定价仍予保留。可见性与可用性相互独立：处于可见状态的模型仍可能因供应商被禁用或尚未完成授权而不可用。
- **invalid**（无效）标记由模型发现或失败测试在取得明确证据时设置，会使模型保持隐藏，直至在模型的操作菜单中选择 **清除无效标记**。只有证明模型不存在或已下线的结构化证据才会自动触发该标记。
- 每位人类用户在 3 分钟内最多可运行 10 次连接测试。过期表单绝不会静默覆盖其他管理员已提交的修改。

## 自定义供应商与模型 {#custom-providers-and-models}

**Add provider** 无需编辑部署文件即可配置连接：标识符、显示名称、协议、基础 URL（base URL）与凭据模式，支持本地与内网端点。在 **Models** 下，**Add model** 允许你[复用共享模型定义](model-definitions.md)并仅填写部署差异，或手动编写自定义定义。**Discover model IDs** 会读取供应商的模型目录：缺失的 ID 会被标记为无效并隐藏，列出的 ID 会清除无效标记，手动隐藏设置则保持不变。目录发现仅识别模型名称，不会推断上下文上限、能力或价格。

模型表单中的 **Context and capabilities** 用于声明服务端实际提供的能力。对于本地推理服务，请填写推理进程实际加载的窗口大小（例如 `32768` token 的 **Combined context window**），而非模型宣传的最大值。**Output token limit** 声明模型的输出上限，不会设置发往供应商的 `max_tokens` 参数。如果供应商因长度超限拒绝请求，Nexus 会尝试有界的上下文压缩修复；若压缩后仍无法容纳，请修正窗口配置并缩短输入。

定价为可选项。未配置价格不会阻止模型使用；系统仍会记录用量数值，未知金额则保持缺省。

在 Nexus 的模型表单中，当模型声明了受支持的缓存周期时，会显示 **Prompt cache lifetime**。选择一个值即可为未显式指定缓存周期的请求设置默认值。**Use request or provider default** 会保留现有默认行为；再次选择该项可清除已保存的自定义选项。可选项遵循所选模型定义。更长的缓存周期可能产生更高费用；该设置不会改变缓存断点（breakpoint）的位置。

保存后的定义会立即对后续请求生效，无需重启进程。在启用通道、保存模型定义，或在安装/升级期间运行 `bin/rails db:prepare` 时，Nexus 会将已配置供应商的目录定义持久化保存在数据库中。当前部署文件中的目录定义优先于数据库中保留的目录快照，因此新增模型与更新后的元数据始终可用。后续目录中移除某个模型或供应商不会删除数据库中已保存的定义。显式删除模型仍会阻止其继续使用；禁用供应商则会保留其配置。

重置（Reset）模型覆盖项会恢复其当前目录定义；若该模型已不在当前目录中，则恢复为保留定义。既无当前目录定义也无保留定义的自定义模型在重置后会消失。供应商凭据、手动隐藏状态与上游不可用标记彼此独立。定义保留机制保护的是配置本身，而非上游服务可用性。在手动替换目录文件前，请在 `nexus` 目录下运行 `bin/rails model_catalog:retain` 保存当前定义，替换完成后再次运行以捕获更新。从未保存过便被移除的定义无法自动恢复。

Kimi Code 使用 `KIMI_CODE_API_KEY` 以及模型 ID `k3.1-pro` 和 `k3.1-pro-highspeed`。中国区 API 访问使用独立的 `moonshot` 供应商与 `MOONSHOT_API_KEY`；国际区 API 访问使用 `moonshot_global` 与 `MOONSHOT_GLOBAL_API_KEY`。API 平台的模型 ID 使用 `kimi-` 前缀，例如 `kimi-k3.1-pro`。Code 订阅凭据不能用于授权上述任一 API 供应商。

Kimi K3.1 Pro 支持共享的 1M token 上下文窗口与视觉输入。Moonshot 已公开其权重与 tiktoken 分词器，Nexus 在这些路由上使用其字节估算规则。[Kimi 指南](https://platform.kimi.com/docs/guide/kimi-k3-1-pro-quickstart) · [公开权重与分词器](https://huggingface.co/moonshotai/Kimi-K3.1-Pro/tree/main)

## 思考模式与推理强度 {#thinking-and-effort}

推理行为使用两个相互独立的请求选项：`reasoning_enabled`（开关）与 `reasoning_effort`（取自模型声明词表的档位值）。声明支持推理的模型默认开启思考；不支持关闭思考的模型会忽略关闭请求。未指定推理强度时，使用模型的 `default_effort`；若模型未设置默认档位，则由供应商自行决定。内置目录在词表允许的范围内，默认将 Anthropic 模型设为 `high`、OpenAI 模型设为 `medium`、开放权重模型设为 `low`。

## 提示词格式适配 {#prompt-format-adaptation}

对于仅接受单条前导 `system` 消息且不支持 `developer` 角色的聊天模板，模型定义可以独立于供应商声明其指令布局：

```yaml
wire_options:
  prompt_format: qwen3_5
```

配置后，Nexus 会在编译请求时将独立指令与前导连续的 `system` 和 `developer` 消息合并为单条 `system` 消息，并将后续位置出现的 `system` 或 `developer` 消息就地转换为 `user` 消息。这是按模型显式声明的编译期适配，不会根据端点响应做猜测推断，也不会额外引入重试或回退策略。

如果某个 OpenAI 兼容聊天端点允许在对话任意位置出现 `system` 消息，但拒绝 `developer` 消息，请改为在供应商或模型定义上设置 `wire_options: {developer_role: system}`。这会完整保留每条指令的原始位置与内容。内置的 Kimi Code 供应商即采用该映射。受支持的取值详见 [wire_options 参考文档](../reference/platform-api/admin-models.md)。

## Codex 订阅授权 {#codex-subscription-authorization}

打开 **OpenAI Codex** 并选择 **Connect**。授权码与进度会显示在同一张卡片内；点击 **Open authorization page** 在浏览器中继续完成登录。Nexus 后台工作进程会自动完成令牌交换、加密存储凭据并启用该供应商——无需导入任何 CLI 刷新令牌。点击 **Disconnect** 会移除已保存的 OAuth 凭据，但保持供应商启用开关不变。在授权尚未完成期间，只有发起该流程的人类用户本人能看到验证链接与授权码。

## 本地模型 {#local-models}

Nexus 通过配置 `credentials: none` 与服务端 API 基础地址的自定义供应商，接入本地 OpenAI 兼容推理服务。请将 `model_id` 设为服务端 `GET /v1/models` 返回的精确 ID，将上下文窗口与服务端实际加载的上下文长度保持一致，且仅在服务端实际加载了所需视觉组件时才声明图像输入能力。对于 Qwen 系列服务端，思考开关会以 `chat_template_kwargs.enable_thinking` 发送，请确认你的推理服务会将其转发给聊天模板。仅凭 HTTP `200` 成功响应不足以证明全部上下文都真正送达了模型：请在已部署的模型上实测指令保持、工具调用、多轮回放与图像输入。
