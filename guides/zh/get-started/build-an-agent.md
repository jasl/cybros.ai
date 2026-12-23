# 构建你自己的 Agent

[安装默认套件](install.md)为你部署了 Nexus 以及默认智能体 rho。本页则是另一条起跑线：当你希望构建拥有自有提示词、定制界面或专属渠道的智能体，希望将 Nexus 内嵌到自有产品中，或者希望把自有机器与内部服务的工具接入平台时，请从这里开始。

## 准备工作 {#what-you-need}

- 一个正在运行的 Nexus 实例。直接使用前文安装的默认套件即可；保留已安装的 rho 也很方便作为对照参考。
- 一个所有者（Owner）或管理员（Admin）账号，并已按照[模型与供应商配置](../operate/models-and-providers.md)启用至少一个可用的文本生成模型。
- 一位人类托管人（Steward）账号，用于为你的程序签发 Agent API Key 或批准 OAuth 连接请求。

## 选择构建形态 {#choose-the-shape}

| 你要构建的目标 | 需要持有的凭据 | 起步指南 |
| --- | --- | --- |
| **Agent（智能体应用）** — 与用户对话并以 Agent 身份作答的产品 | 成员凭据（代表该 Agent 的成员身份）+ 传输凭据（其自有工具收件箱） | [Agent API 快速开始](../build/quickstart.md) |
| **Runner（环境执行器）** — 绑定在具体主机或容器上的本地工具集 | 仅需传输凭据 | [Runner 快速开始](../runners/quickstart.md) |
| **Tool provider（工具提供方）** — 从共享池按工具名称提供外部工具服务 | 仅需传输凭据 | [工具提供方池](../runners/tool-providers.md) |
| **直接模型集成** — 无需会话状态，直接通过统一网关调用模型 | Agent 的成员凭据 | [直接模型调用](../build/direct-model-calls.md) |

一个 Agent 应用也可以在同一进程中为所在机器实现内置 Runner：其应用地址通过同一份传输凭据同时宣告 `agent` 与 `runner` 两种服务角色。你可以使用任意编程语言自行实现这一模式，完全不依赖 rho 或 `rho-env`。详见[在你的 Agent 中实现内置 Runner](../runners/index.md#implement-a-runner-in-your-agent)。

## 选择开发语言 {#choose-a-language}

| 语言与包名 | 当前状态 | 提供的能力 |
| --- | --- | --- |
| **Ruby** — `cybros_agent` | 已就绪 | 设备配对与凭据自动轮换、完整覆盖成员平面与执行器平面资源、持久化事件流跟随器、强类型步骤编排，以及可选的实时 WebSocket 模块。rho 正是基于它构建的。 |
| **JavaScript / TypeScript** — `@cybros/agent` | 仓库源码包 | 面向 Node.js 的强类型异步客户端；详见 [TypeScript SDK](../build/sdk-typescript.md)。 |
| **Rust** — `cybros-agent` | 仓库源码 Crate | 基于 Tokio 的强类型异步客户端；详见 [Rust SDK](../build/sdk-rust.md)。 |
| **其他任意语言** | 直接对接 HTTP 契约 | 标准 Bearer 鉴权、JSON 响应封装、幂等键（`Idempotency-Key`）、不透明分页游标，以及完整公开文档化的持久化事件跟随流程。详见[参考总览](../reference/index.md)。 |

详见 [官方 SDK 总览](../build/sdks.md)。

如果你想先跑通一个完全独立的最小可运行示例，请参阅[运行独立 TypeScript Agent](../build/standalone-agent.md)：它会完成连接、注册并执行一个本地工具、在模拟进程退出后自动恢复已受理的执行任务并下载最终结果。

## 开发接入路径 {#the-path}

1. **建立连接。** 使用由人类托管人签发的 Agent API Key，或选定一个稳定的安装标识符并走完 OAuth 设备码授权流程，妥善私密保存凭据。参阅[凭据与权限平面](../build/credentials-and-planes.md)。
2. **声明 Agent 配置。** 通过一次原子写入声明工具列表、审批模式与规则、提示词组装方式、压缩策略、默认/回退模型及生命周期钩子，并上传提示词文档。参阅[Agent 与配置声明](../build/agents-and-configuration.md)。
3. **发起多轮对话。** 创建或复用工作区，创建会话，提交输入，先通过 HTTP 轮询跟踪直至生成最终回复，随后再接入 Action Cable 降低延迟。参阅[Agent API 快速开始](../build/quickstart.md)、[持久事件与实时流](../build/events-and-streaming.md)。
4. **提供工具服务。** 宣告你的执行器提供哪些工具，从收件箱排他认领调用任务，提交执行结果并发布文件捕获产物。参阅[收件箱认领与结果提交](../runners/claims-and-results.md)。
5. **协同人工决策。** 将收件箱中收到的审批请求与结构化追问渲染到你自己的产品界面中供用户拍板。参阅[审批模式与规则](../build/approvals-and-rules.md)。
6. **进阶编排能力。** 探索子任务委托与子智能体、定时任务、生命周期钩子、记忆集合与键值存储，以及直接模型调用。参阅[构建自定义 Agent](../build/index.md)。

## 参考 rho 源码实现 {#learn-from-rho}

由于 rho 百分之百只调用公开 API，它的源代码就是一套最完整的实战范例。代码仓库位于 [jasl/cybros.ai](https://github.com/jasl/cybros.ai)，rho 相关各包位于 `agents/rho/` 目录下：

| 你想了解的功能 | rho 中对应的源码模块 |
| --- | --- |
| 设备配对、凭据持久化与轮换、`settings.json` 配置管理 | `rho` — 守护进程核心与 CLI |
| 跟随会话状态、在前端渲染流式回答、工具审批与追问表单 | `rho-webui` — 构建在守护进程控制 API 之上的原生浏览器 ES 模块 |
| 收件箱认领循环、文件与 Shell 工具、工作区快照（checkpoints）、后台进程管理 | `rho-env` |
| 用 JavaScript 编排工具与模型调用（编程式工具调用） | `rho-codemode` |
| 接入外部消息渠道：准入控制、会话路由与消息投递 | `rho-ingress-telegram` |
| 将 MCP 服务器作为工具接入（含 CLI OAuth 登录） | `rho-mcp` |
| 在 Runner 侧安全抓取网页并做 SSRF 防护 | `rho-web-tools` |
| 通过标准协议对接代码编辑器，以及向其他外部 Agent 委托任务 | `rho-acp`、`rho-acp-client` |

你的应用完全不必长成 rho 的样子：一个不带任何 Runner 的纯聊天机器人、一个没有对话界面的后台自动化工作流服务，或者在同一个 Nexus 上与 rho 并肩运行、拥有不同人设与更严格审批规则的第二个专业智能体，在 Nexus 眼中都是平等的标准 Agent。
