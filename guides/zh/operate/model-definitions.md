# 复用共享模型定义

共享模型定义用于提供模型的上下文上限、能力声明以及可选的分词器，而不将其绑定到特定供应商或价格。当你为目录中已有的模型接入本地部署或新增另一家供应商时，可以直接复用共享定义。

## 在设置界面中选择定义 {#choose-a-definition-in-settings}

1. 在 **Nexus → Model providers** 或 rho 的 **Nexus** 页面中打开目标供应商，点击 **Add model**。
2. 在 **Model definition** 下选择对应模型。选择 **Custom definition** 仍可完全手动编写。
3. 输入服务端实际接受的精确 **Model ID**（可以与共享定义的名称不同）。
4. 将上下文与能力字段留空以继承默认值。如果服务端加载了更小的上下文，请填写其真实上限；例如 32K 本地部署，请在 **Combined context window** 中输入 **32768**。
5. 将 **Pricing** 保持为 **No cost estimate**，或填入该供应商的单价，然后保存。

在 Nexus 中选定共享定义后，展开**定义的默认值**即可查看上下文上限与能力摘要。在 rho WebUI 中，选择共享定义即可看到这些信息。留空的上下文字段会以提示形式展示继承值，输入框本身保持为空。工具调用与流式传输控件会显示模型声明的默认值；若定义未指定，则注明由协议层提供默认值。切换所选定义会刷新这些默认值，并保留你已显式填写的覆盖项。

在 **Input media** 下，你可以保持继承，也可以自定义受支持的输入模态集合。对于纯文本本地部署，请选择自定义选项并取消勾选所有媒体复选框，这会保存一个显式的空列表。包括推理能力在内的其他能力仍会显示在定义摘要中；对于表单未编辑的字段，保存时会保留其既有的覆盖配置。

保存后的配置记录的是定义引用与你的覆盖项，而不会把所有继承值静态复制进自定义模型。因此，当共享定义本身发生更新并被 Nexus 重新加载时，继承它的模型也会自动获得新目录中的变更。

上下文上限构成一个完整的部署契约：将所有上限留空会完整继承该契约；一旦填写其中任一上限，就会整体替换整组上下文上限。共享输入/输出总窗口与独立输入窗口不可混用。保持默认状态的能力控件会优先继承所选模型的值；若模型未指定，则回退到协议默认值。

当任一上下文上限被覆盖时，模型原有的其他上限仅作参考展示，不再被继承。点击 **Use model limits** 会清除整组上限覆盖（包括此前保存过的空 `limits` 块），恢复继承关系。若未做修改直接保存，原有的空 `limits` 块仍会作为显式覆盖保留。

## 在 YAML 中引用定义 {#reference-a-definition-in-yaml}

内置共享定义位于 `nexus/config/model_catalog/00_models_*.yml`。各供应商文件仅保存模型引用及该供应商特有的差异项。`nexus/config.d` 下的运维自定义文件使用相同语法；也可通过 `MODEL_CATALOG_OVERRIDE_DIR` 指定其他目录。

以下示例为 32K 上下文的本地推理服务复用内置的 Qwen Flash Next 定义：

```yaml
schema_version: cybros.model_catalog.v1
providers:
  local:
    api_format: openai_compatible_chat
    base_url: http://your-model-server:8000/v1
    credentials: none
models:
  local/qwen-flash:
    inherit: qwen3.8-flash-next
    model_id: Qwen/Qwen3.8-Flash-Next
    limits:
      combined_input_output_tokens: 32768
```

请填写服务端实际返回的模型 ID；模型目录不会主动连接端点，也不会自动探测已加载的上下文大小。如果该部署仅支持纯文本输入，请添加 `input_modalities: []` 覆盖模型的媒体能力。有关服务端思考开关与验证步骤，请参阅[本地模型](models-and-providers.md#local-models)。

编辑部署文件后，请重启 Nexus 及其工作进程。格式错误的文件或未知的 `inherit` 引用会导致目录拒绝加载。通过浏览器界面或 API 保存的更改无需重启即可对后续请求生效。

## 新增共享定义 {#add-a-shared-definition}

目录片段文件可以在 `providers`、`models` 与 `selectors` 旁并列声明 `model_definitions` 映射。每个名称标识一条可复用的定义，它本身既不是供应商路由，也不是发往上游请求的模型 ID。

```yaml
schema_version: cybros.model_catalog.v1
model_definitions:
  example-text-model:
    display_name: Example text model
    limits:
      combined_input_output_tokens: 131072
      output_tokens: 8192
    reasoning:
      disable_supported: true
      default_enabled: true
```

共享定义支持声明模型能力、`display_name`、`token_counter` 与显式的 `model_identity`。共享定义不能再继承另一条定义，也不包含定价、原生计费契约、供应商请求 ID、协议、超时上限或 `wire_options`。与特定供应商绑定的媒体规则、服务等级（service tier）以及推理历史重放格式仍保存在供应商侧的模型条目上。定义共享的模型属性并不代表两条供应商路由服务的是可供自动故障转移的同一精确版本。

所有共享定义都会在加载时接受校验，即使当前没有任何路由引用它。内置目录中不允许出现重名定义。在运维自定义目录中，通用文件先加载，`<name>.<environment>.yml` 环境文件后加载；后加载的同名定义会整体替换先前的定义。

## 覆盖继承值 {#override-inherited-values}

| 值类型 | 覆盖行为 |
| --- | --- |
| 省略字段 | 保留共享定义中的原值。 |
| 对象（Object） | 按命名成员递归合并。 |
| `limits` 对象 | 整体替换完整的 `limits` 对象。 |
| 数组（Array） | 整体替换数组；`[]` 会清空该列表。 |
| 标量、`false` 或 `null` | 替换原值，并受该字段自身的校验规则约束。 |

空对象通常不会改动任何内容，但 `limits: {}` 会清除继承的窗口配置并回退到协议层的既有默认值——它不会创建无上限窗口。`null` 是显式值而非删除操作符：例如 `token_counter: null` 表示选用字节估算器，而将 token 上限设为 `null` 则是无效配置。顶层平铺的能力字段与嵌套在 `capabilities` 下的同名字段语义完全相同；若同一条目中同时出现两种写法，以嵌套在 `capabilities` 下的值为准。

上述合并规则仅适用于模型条目显式声明的 `inherit` 引用。文件叠加（overlay）与数据库模型保存（upsert）仍会整体替换完整的模型条目。数据库保存操作会记录其声明的引用与覆盖项；重置该条目则会恢复底层文件中的定义。

定价在各供应商的模型条目上单独配置。省略定价会使成本保持未知，但不会阻止模型调用。[模型定义管理 API](../reference/platform-api/admin-models.md#author-model-definitions) 接受相同的继承语法。

## 下一步 {#next}

- [模型与供应商配置](models-and-providers.md)
- [通过 API 编写模型定义](../reference/platform-api/admin-models.md)
