# 内核工具

由 Nexus 内核直接原生提供服务的工具集合。每个内核工具都拥有唯一的规范名称 `source.category.name` 以及简短的线上传输别名（wire alias）；模型在上下文中看到的是短别名。Agent 声明内核工具时，既可以与 Nexus 目录接口（`GET /agent_api/v1/tools`）返回的 JSON 字节级一致，也可以使用紧凑别名语法；Agent 还可以为内核工具声明自定义别名与参数映射，此时模型以自定义别名发起调用，内核解析后仍按规范名称执行。

| 规范名称（Canonical） | 线上别名（Wire name） | 用途 |
| --- | --- | --- |
| `nexus.graph.delegate_task` | `delegate_task` | 在当前 Run 内派生一个上下文为空、可独立指定模型并收窄工具集的子模型分支；`wait` 与 `lifetime` 语义详见 [DAG 与代码编排](../build/orchestration.md) |
| `nexus.graph.wait` | `wait` | 按 Run 与 task key 在有限超时内观察已有 Task 的完成状态，而不转移其所有权 |
| `nexus.human.ask` | `ask` | 向人类成员挂起追问提示与可选候选项；在收到回答或超时过期前挂起当前分支 |
| `nexus.conversation.spawn` | `spawn` | 基于已捕获的 `declaration`（或在未声明目录时走通用身份路径）创建子会话并发送首条请求 |
| `nexus.conversation.send` | `send` | 按目标地址或 Conversation 链接投递归接收方所有的普通消息；精确 Run 介入（steering）须显式指定 |
| `nexus.conversation.links` | `links` | 发现属于当前调用 Conversation 与回答 Agent 的双向通信链接 |
| `nexus.conversation.request` | `request` | 向已有 Conversation 请求执行工作并精确观察该次请求的完成结果 |
| `nexus.conversation.status` | `status` | 读取某个会话或其下属工作的当前状态 |
| `nexus.conversation.cancel` | `cancel` | 请求取消由当前 Run 发起的工作 |
| `nexus.conversation.read` | `session_read` | 读取可见会话上下文（含未完成轮次）；传入 `include_execution` 可附加已持久化的执行进度 |
| `nexus.conversation.search` | `session_search` | 在可见会话历史中执行关键词搜索 |
| `nexus.memory.ls` | `memory_ls` | 列出当前已绑定记忆作用域内的文档 |
| `nexus.memory.read` | `memory_read` | 读取单篇记忆文档 |
| `nexus.memory.grep` | `memory_grep` | 在记忆文档正文中搜索文本 |
| `nexus.memory.write` | `memory_write` | 创建或整体替换记忆文档 |
| `nexus.memory.edit` | `memory_edit` | 按条件编辑记忆文档 |
| `nexus.memory.delete` | `memory_delete` | 删除记忆文档 |
| `nexus.image.generate` | `image_generate` | 使用当前执行已捕获的图像模型生成或编辑图片 |
| `nexus.schedules.read` | `read_schedules` | 列出、查看当前会话的定时调度，并读取其历史触发记录 |
| `nexus.schedules.manage` | `manage_schedule` | 创建、编辑、暂停、恢复或取消当前会话的定时调度，或通过 `set_result_wake` 覆盖当前定时触发的唤醒策略 |
| `nexus.tools.search` | `tool_search` | 按名称、任务关键词或 Runner 加工具名搜索当前执行可用的工具与技能（skills） |
| `nexus.tools.call` | `tool_call` | 调用通过搜索发现的精确可调用工具（含延迟加载 Schema 的工具） |
| `nexus.runners.list` | `runners_list` | 列出当前执行可寻址的 Runner 及其环境元数据 |
| `nexus.models.list` | `models_list` | 查询当前可用模型的引用名、模型身份、能力与定价；可选不区分大小写的 `query`、`limit`（默认 20，最大 100）与 `offset`（默认 0），返回 `models`、`total`、`offset` 与可空 `next_offset` |
| `nexus.skill.load` | `skill` | 从已接受的技能来源按需加载单个技能的完整指令内容 |

新发起的直接寻址 `send`、`request` 与 `spawn` 调用以当前 Run 的回答 Agent 作为发送方，受所在 Workspace [Agent 消息策略](agent-api/workspaces.md#read-messaging)中接收方 Agent 的 Public/Private 设置约束。已被接受的工作及内核回执投递保留原有投递规则；`status`、`cancel` 与历史读取保留各自既有的授权校验。

记忆工具族（`nexus.memory.*`）是唯一允许被外部接管的内核工具族：在 Workspace 显式开启允许开关的前提下，工具提供方（tool provider）可以接管它，且必须整族一并接管。

所有内核工具与其他工具一样都必须经过内核审批阶段；实践中通常通过审批规则放行 `ask`、记忆工具族与 `delegate_task`。由模型派生的分支在已声明 `delegate_task` 且未被显式收窄剔除时会自动继承它（与 `spawn` 并列），内核本身不设嵌套深度硬编码上限。

各工具的精确 JSON Schema、别名语法与导入规则详见 [Run 工具目录与别名](agent-api/run-tools.md#the-kernel-tool-catalog)；编排类工具的完整语义详见 [Run 编排工具](agent-api/run-orchestration.md#the-nine-tools)。

`session_search` 支持在单个 Workspace 内组合归档状态、辅助会话与默认回答者筛选条件。搜索结果返回精确命中的候选回答 UUID、字段名以及不透明的摘要定位符 `location`（标题命中时为 `null`）。应用可通过[有界字段读取接口](agent-api/conversation-history.md#read-an-exact-field)打开该段已保存文本（含已受理的后续追加消息）。`session_read` 则保持其既有的当前激活候选上下文语义。

## 图像生成（Images） {#images}

`image_generate` 必填参数为 `prompt`。可选的 `configuration` 传递图像模型的生成选项；可选的 `reference_upload_public_ids` 按顺序传入已绑定到当前调用 Run 或其可见会话历史的图像上传 UUID 列表。本地参考图须先通过 Runner 文件工具上传获取 UUID 后再调用——本工具不接受本地文件路径作为图像引用。

所用模型取自已捕获的执行配置字段 `image_model`，调用方无法在工具参数中临时切换其他模型路由。Nexus 会在该工具的 `expansion_parent` 关系下创建一个受等待的 `image_generation` 类型 ModelTask，复用标准的调用尝试、Stop、暂停与重试生命周期，但不附带文本对话历史、工具定义、推理控制项或文本模型故障转移候选链。

图像任务的输出包含持久化的 `nexus://uploads/<public_id>` 资源链接。这些上传记录直接共享供应商返回结果经校验后存储的底层 Blob，客户端应用通过常规附件接口读取或下载，无需应用侧执行器参与生成或发布。

## 定时调度工具（Schedules） {#schedules}

`read_schedules` 接受 `action: list`、`show` 或 `history`（后两者要求提供 `job_id`）。列表查询支持 `1` 至 `50` 的 `limit`（默认 30）以及以 `next_after` 返回的 UUID 游标 `after`。注意该工具游标与 HTTP API 的不透明分页令牌互不通用。

若单次读取超出工具结果体积上限，调用将以 `result_too_large` 结束；此时请调小列表 `limit`，或改用 Schedules HTTP API 读取完整记录。

`manage_schedule` 接受 `create`、`update`、`pause`、`resume`、`cancel` 与 `set_result_wake`。创建时必填 `prompt` 与 `rule`；创建与更新均支持 `wake`（`auto` 或 `passive`）；更新还要求传入 `job_id` 与 `expected_lock_version`；暂停、恢复与取消要求传入 `job_id`。

在由定时调度触发的原始子执行内部，调用 `{"action":"set_result_wake","wake":"auto"}` 可请求父会话针对本次触发结果立即唤醒回复；设为 `passive` 则仅将回执静默写入父会话历史。该动作无需传入 `job_id`，返回所选的 `wake` 与本次触发对应的 `input_public_id`，而定时任务本身的默认唤醒配置保持不变。

管理操作结果通常直接内联返回已保存的完整记录；若完整 `prompt` 会导致超出工具结果体积上限，则仅返回 `public_id`、`status`、`lock_version` 与 `next_run_at`，完整指令仍可通过 Schedule API 资源读取。

创建定时调度会冻结捕获发起该调用轮次的回答 Agent、配置声明、模型、工具集与审批策略——模型仅负责提供未来执行的指令文本与时钟规则，不能切换执行身份或越权构造新的执行策略。源 Run 仅作为来源溯源记录，源 Run 正常结束或被 Stop 都不会取消已创建的定时调度。周期规则、派发与子结果均复用标准的[定时调度资源](agent-api/schedules.md)。

跨会话链接消息使用[会话通信链接](agent-api/conversation-links.md)的固定端点；通信链接不授予对端历史读取权或执行控制权。
