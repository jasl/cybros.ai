# 插件、Code Mode 与扩展包

rho 的各项功能均以模块化插件（plugins）的形式组织：包括各类工具扩展、浏览器 WebUI 页面、Telegram 接入、生命周期钩子与 Code mode。所有插件均在同一个入口集中管理配置。

## 管理插件 {#manage-plugins}

打开 **Plugins** 页面即可列出所有已安装的插件（含当前已禁用的插件），查看其已保存的覆盖配置、当前生效默认值及运行就绪状态。你可以在可视化表单或 JSON 视图中编辑配置，然后点击 **Save** 保存。交互式编辑若格式校验未通过，修改会留在前端草稿中，不会破坏磁盘上的已保存文件。点击 **Restore default** 可移除自定义覆盖项；若手动填入一个恰好等于当前默认值的显式数值，该值仍会作为显式保存的选择保留下来。密钥类只写字段提供保持原值（keep）、替换（replace）与清空（clear）三种操作，绝不会回显明文密钥。

命令行使用同一个配置管理源：

```sh
rho extensions list
rho extensions enable rho.mcp
rho extensions disable rho.mcp
rho extensions configure rho.coding '[{"op":"set","path":["bash_timeout_seconds"],"value":90}]'
rho extensions configure rho.coding '[{"op":"unset","path":["bash_timeout_seconds"]}]'
```

所有配置统一保存在 `<RHO_HOME>/settings.json` 中。常规配置修改会立即生效并作用于后续新发起的工作；持有独占进程级状态的插件则会继续维持旧实例运行，并在保存返回结果中明确提示需要重启 `rho` 后生效。即使将所有可选插件全部禁用，经过鉴权的核心插件管理与 CLI 恢复能力依然保持可用：随时执行 `rho extensions enable rho.webui` 即可恢复浏览器页面，而浏览器页面自身也绝不会提供“关掉当前承载页面的 WebUI 插件”这种自锁开关。

如需直接手工编辑 `settings.json` 文件，请务必先停止 `rho` 守护进程。

## 内置插件清单 {#bundled-plugins}

| 插件 ID | 提供能力 | 默认状态 |
| --- | --- | --- |
| `rho.coding` | Runner 侧文件与 Shell 工具（`read`、`write`、`edit`、`bash`、`grep`、`find`、`ls`、`file_import`、`file_publish`）及项目技能（skill）加载 | 开启 |
| `rho.processes` | 后台长进程管理工具（`start_process`、`list_processes`、`read_process`、`stop_process`） | 开启 |
| `rho.checkpoints` | 写盘前工作区快照与 **Edited files** 文件改动差异捕获 | 开启 |
| `rho.webui` | 浏览器 WebUI 控制台页面 | 开启 |
| `rho.codemode` | `code` 工具：通过嵌入式 V8 JavaScript 虚拟机编排多工具与模型调用 | 开启 |
| `rho.web_tools` | `web_fetch`：将公开网页读取为 Markdown、纯文本或保存为本地文件 | 开启 |
| `rho.conventions` | 自动发现并加载项目根目录下的 `AGENTS.md` 与 `CLAUDE.md` 工程规范 | 开启 |
| `rho.guard` | 高危破坏性命令拦截与受保护安装目录写保护护栏 | 开启 |
| `rho.packages` | 本地受管扩展包开发与安装（`list_extensions`、`manage_extension`） | 开启 |
| `rho.until` | 验收命令循环模式（`rho run --until`） | 开启 |
| `rho.memory_review` | 可选的回复后后台自动记忆复盘 | 开启 |
| `rho.compaction` | 为 Nexus 上下文压缩指定可选摘要模型 | 开启 |
| `rho.schedules` | 启用 Nexus 定时调度工具集 | 开启 |
| `rho.images` | 启用 Nexus 图像生成工具（需将 `model` 配置为可用图像生成模型） | 开启 |
| `rho.lifecycle_hooks` | 在轮次启动、上下文压缩与停止时触发执行器钩子工具 | 开启（`{}`） |
| `rho.terminal` | 基于 WebRTC 的交互式 PTY 终端 | 关闭 |
| `rho.mcp` | 接入外部 MCP 服务器工具（支持 `stdio` 与流式 HTTP），含 CLI OAuth 登录 | 关闭 |
| `rho.browser` | Playwright 浏览器自动化工具（安装好 Playwright 与 Chromium 后通过 `rho extensions enable rho.browser` 启用） | 关闭 |
| `rho.ingress_telegram` | [Telegram](telegram.md) 共享连接池与绑定具体目标的持久化 Bot | 关闭 |
| `rho.acp-client` | `delegate_agent`：将任务委托给已配置的外部 ACP 智能体（支持转发 PDF 附件） | 关闭 |

除非运维者显式开启 `allow_private_network: true`，`web_fetch` 默认仅允许访问公网地址以防范内网 SSRF。MCP 工具会保留带来源前缀的可调用名称，可通过 `rho mcp`、`rho mcp enable`、`disable`、`probe`、`login` 与 `logout` 管理各个本地 MCP 服务。

上述 `rho mcp` 系列命令管理的是 `rho.mcp` 插件维护的本地连接，其工具默认对主智能体与所有 Bot 开放；你可以在 **Settings › Agent Presets › MCP connections and tools** 中按预设关闭整条连接或单个工具，子智能体则会继承直接父任务的选择并支持在角色预设中进一步收窄。Nexus 托管的 HTTP MCP 连接也会出现在同一个 [Agent 预设选择器](agent-presets.md#connect-nexus-mcp-tools)中，并直接在 Nexus 内核中执行。rho 在捕获每次任务声明时会为不同来源解析生成无冲突的稳定可调用名称，两类 MCP 来源可无缝混用。

## Code Mode（代码模式） {#code-mode}

Code mode 允许模型编写一段 JavaScript 代码来一次性协同调度多次工具与子模型调用，而不必每调一个工具都往返一轮大模型推理。`code` 工具会在一个全新的隔离 V8 虚拟机中执行有界脚本（无本地文件系统、无网络套接字、无模块加载器、无系统时钟、无随机源）：脚本只能调用当前已声明的合法工具与 `nexus.model`，异步 `await` 真实返回结果，并自行筛选提炼最终需要回传给主模型上下文的数据。

该 JavaScript 虚拟机运行在 `rho` 进程内：在脚本等待子调用结果并继续向下执行期间，`rho` 守护进程必须保持在线。Nexus 会完整持久化所有派生的子任务及其结果，但如果 `rho` 进程中途退出，Nexus 无法替它恢复内存中的 V8 虚拟机执行栈。

Code mode 默认开启。你可以在 **Plugins → Code mode** 中修改全局默认值，或通过命令行控制：

```sh
rho extensions configure rho.codemode '[{"op":"set","path":["default"],"value":"off"}]'
rho run "Compare these files" --code-mode
rho run "Summarize this project" --no-code-mode
```

主智能体（Main Agent）会话输入框旁配有独立的 **Code mode** 与 **Subagent** 两个切换按钮，点击后会立即保存当前会话自己的开关状态。全局默认值仅决定新建主会话的初始状态，修改全局默认值绝不会回改已有会话；开启 Side 侧边分支或 Fork 分支时会复制源会话的选择；ACP 编辑器会话同样暴露 `code_mode` 开关。所有 Bot 的主会话始终固定关闭 Code mode（在 Telegram 中发送 `/codemode` 会说明此策略）。每个 Bot 在自身设置中拥有默认开启的独立 **Subagent** 开关：将其关闭后，该 Bot 会在后续收到新输入时（含当前既有会话）直接在主会话内亲自执行工具并等待结果，而此前已受理在途的子工作器及其捕获的工具集保持不变。

关闭 Code mode 会在后续由 rho 发起的新轮次中移除 `code` 工具及其编写提示，常规单个工具调用不受影响；关闭 Subagent 会在后续新输入中移除角色派生（spawn）与有界子任务委托能力，但不会取消此前已受理的子工作器——在途子工作器仍可正常跑完、汇报结果并在原会话中受控管理。显式配置的外部 ACP 客户端工具保留各自独立的启用配置。新建主会话的 Subagent 全局默认值位于 **Settings › Defaults › Agent behavior › Subagent for new Main Agent conversations**（默认开启）。人工创建的定时任务会冻结创建时刻所属会话的模式选择，后续修改会话开关不会改写已有定时任务；重新生成（Regenerate）则会严格按原请求当时的工具列表重放。

## 受管本地扩展包 {#managed-local-packages}

虽然受保护的 rho 核心安装目录禁止被普通文件或 Shell 工具直接篡改，但内置的 `rho.packages` 允许你在可写工作目录中开发并安装个人扩展包。你可以通过 **Plugins › Managed packages** 界面、`rho extensions packages` 命令，或让智能体调用 `list_extensions` 与 `manage_extension`（支持 `install`、`check`、`activate`、`disable`、`rollback`）进行管理。每个候选包都会先复制到受管存储目录并通过显式检查后才会激活；涉及独占进程级状态的扩展包会在需要重启守护进程时给出明确提示。

## Until 验收循环模式 {#until-mode}

`rho run --until`（启用 `rho-dev` 时也可写作 `rho do --until`）利用 rho 内置的观察器（observer）自动运行验收检查命令、判断停止条件、解除续航挂起锁（continuation hold），并在验收未通过时自动提交下一轮尝试。已经被 Nexus 受理的单轮工作即使在 `rho` 临时离线期间也能跑完；随后的续航挂起锁会无截止时间地原地等待，直到 `rho` 重新上线恢复原续航流程或由你手动停止，绝不会在 `rho` 缺席时盲目开启下一轮尝试。

`rho` 重启上线后，Until 恢复机制会直接从 Nexus 读取未完成的工作及保存的循环策略（即便本地事件跟随缓存丢失或会话已被归档也能恢复）：它会核对原始 Run 并直接消费已经提交入库的检查命令结果，不会重复执行已跑完的检查（即使离线超过 24 小时也一样）。等待期间状态保持为运行中，不会仅仅因为 `rho` 暂时离线就触发人工异常告警。处于手动暂停（paused）状态的工作继续保持暂停；已被停止（stopped）、取消（canceled）或放弃（abandoned）的工作绝不会被重新唤醒。恢复流程要求 `rho` 当前持有有效的成员连接凭据；验收检查工具与业务工具依然各自遵循常规的执行超时、认领锁与不确定结果处理规则；新一轮业务尝试依然照常经过完整的权限与审批关卡，无限期挂起等待绝不会变相延长临时的交互授权窗口；恢复流程也不会凭空还原已丢失的 Code Mode 内存虚拟机或自动重放结果状态不明的工具副作用。

若首次创建 Until 请求时因网络中断导致结果不确定，请携带完全相同的幂等请求标识与完全一致的初始参数重试：如果在同一个请求标识下篡改了提示词、Until 检查命令、最大尝试次数、模型、模式开关或执行环境上下文，服务端会在触碰任何会话策略或环境配置之前直接返回幂等冲突错误；原封不动的重试则会安全补完中断的创建流程，完整保留后续会话设置与原始 Until Run 绑定（包括清除本地缓存后的最大尝试次数约束）。
