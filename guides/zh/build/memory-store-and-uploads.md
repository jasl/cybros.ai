# 记忆集合、KV 存储与上传

Nexus 提供三类用途分明的持久化状态，每一类在内核中都有唯一明确的归属方：

| 状态类型 | 适用场景 | 读取主体 |
| --- | --- | --- |
| 记忆（Memory） | 模型可读的长期文本记忆：笔记、架构决策、技能文档 | 模型（通过内核记忆工具与提示词组装注入） |
| 键值存储（Store entries） | 应用私有的不透明 JSON 状态：路由映射、断线恢复游标与投递状态 | 仅限应用自身 |
| 文件上传（Uploads） | 二进制文件字节：输入附件，以及执行器发布的运行产物捕获（captures） | 模型（在支持对应媒体类型时）、应用与人类用户 |

Agent 的业务数据应尽可能统一持久化在 Nexus 中。本地工作目录中的项目文件归 Runner 管理；应用自身的源代码与已安装扩展包则留在应用本地安装目录中。

## 记忆集合（Memory） {#memory}

记忆文档归属于记忆集合（MemoryCollection），每个集合拥有稳定的公开 UUID 与唯一所有者。会话通过 `conversation/`、`workspace/`、`agent/` 与 `speaker/` 等逻辑路径前缀挂载选定的记忆集合。记忆路径是数据库逻辑路径而非 Runner 本地磁盘文件；不同回答方 Agent 与不同发言人（Speaker）之间的记忆笔记跨越各个会话与工作区严格隔离。

- 使用[记忆集合 API](../reference/agent-api/memory-collections.md) 按所有者作用域发现或创建集合、按 UUID 管理生命周期，以及操作集合内的相对文档路径。单个用户、工作区或会话均可拥有多个集合。
- 使用[会话记忆 API](../reference/agent-api/conversation-memory.md) 按当前会话挂载的逻辑路径读写文档。HTTP 写操作会校验集合 UUID 及文档 UUID/版本号（CAS 条件），而面向模型的内核记忆工具不要求调用方传入这些 CAS 参数。
- 挂载关系本身不凭空授予越权访问；profile 上的 `memory_context_limit` 可进一步收紧执行期可见根路径与读写权限。例如 rho 的外部渠道 Bot 仅允许读写会话（`conversation/`）与发言人（`speaker/`）记忆、只读访问工作区（`workspace/`）记忆，并完全排除 Agent 私有记忆与人类所有者个人笔记。
- 相对路径下的 `speaker/` 记忆在输入物化（materialization）时按该输入的发言主体解析。管理接口可显式指定目标主体，只读查询不会凭空初始化空集合。任务委托（delegation）会保留发言主体身份，但切换为读取接收方 Agent 自己记录的笔记。
- 归档（Archive）会将集合变为只读；删除（Delete）会使集合不可访问，但不会强行中断正在运行的消费方。已冻结的历史执行快照不会自动切换去读取新建的替代集合。
- 技能（Skills）同样以文档形式存储：有效挂载关系约束数据库侧技能来源，同时已声明的 Runner 也可以额外提供工作目录内的技能文档。

Nexus 内核负责提供底层存储与挂载机制，记忆提取与相关性排序策略则归应用所有。Nexus 不会在会话结束后自动提取记忆；rho 为此提供了可选的[后台记忆审阅](../use/files-images-memory.md#background-memory-review)功能。模型声称“我已经记住了某事”应当以一次真正成功的记忆写入工具调用为凭。

## 键值存储（Store entries） {#store-entries}

提供有界、带命名空间的 JSON 当前值存储，支持挂载在三类宿主资源下：工作区、会话以及当前调用主体自身的 profile。

```http
GET/POST  /agent_api/v1/workspaces/{id}/store_entries
GET/POST  /agent_api/v1/workspaces/{id}/conversations/{id}/store_entries
GET/POST  /agent_api/v1/profile/store_entries
```

条目以 `namespace` 与 `key` 唯一索引，可保存包括 `null` 在内的任意合法 JSON 值。建议在触发外部副作用之前先行写入状态，以便应用崩溃重启后据此恢复。工作区与会话级存储的创建接口要求提供 `Idempotency-Key` 并支持重放创建回执；`/agent_api/v1/profile/store_entries` 不保留幂等回执，若键已存在则直接返回 `409 key_taken`。读写请求共享所属资源的速率限制配额。

## 文件上传（Uploads） {#uploads}

请先上传暂存二进制字节流，再在会话输入或 `InferenceRequest` 中按引用挂载；运行中介入指令（`steer`）不支持携带附件。

```http
POST /agent_api/v1/uploads                       # stage bytes (member plane)
GET  /agent_api/v1/uploads/{id}                  # upload metadata
GET  /agent_api/v1/uploads/{id}/bytes            # read, with HTTP Range
GET  /agent_api/v1/uploads/{id}/thumbnail        # 256 px on the longest edge
GET  /agent_api/v1/uploads/{id}/preview          # 1600 px
POST /agent_api/v1/executor/uploads              # an executor publishes a capture
```

- 当所选模型支持原生多模态输入时，图片与 PDF 会以内生内容块直接送入模型；其余文件则通过附件工具引用供模型按需读取。
- 读取权限遵循统一规则：仅上传创建者本人，或对引用该文件的某条可读记录（如输入附件、工具结果捕获项）拥有读取权限的成员方可读取；无权访问或不存在的资源统一返回 `404`。
- 上传对象一经写入即不可变，并携带强 `ETag`；请求头 `If-None-Match` 命中时直接返回 `304`。
- 缩略图与预览图生成接口限流为每分钟 30 次；对于不支持生成图像预览的文件类型，返回 `representation_unavailable`。
- 执行器通过专属的 `/agent_api/v1/executor/uploads` 接口发布运行产物捕获（capture），并在提交任务结果时将其作为 `resource_link` 引用以完成权限绑定。详见[产物捕获与按需读文件](../runners/captures-and-files.md)。

完整接口规范请参阅记忆部分的[会话记忆参考](../reference/agent-api/conversation-memory.md)与[个人记忆集合参考](../reference/agent-api/profile-memory.md)，以及[键值存储参考](../reference/agent-api/store-entries.md)和[文件上传参考](../reference/agent-api/uploads.md)。
