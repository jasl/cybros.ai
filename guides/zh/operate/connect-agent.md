# 连接并查看 Agent

在 Nexus 的 **Overview** 点击 **Connect an Agent**（或在 **Agents** 页面点击 **Connect agent**），即可配对连接现成的智能体应用，或为你自行开发的程序注册独立身份。页面顶部会显示当前解析出的公开网关访问地址（**Gateway URL**），方便在 NAS、局域网或反向代理环境下核对协议与端口。Nexus 负责管理身份、凭据、持久化运行状态与执行结果；上层应用则自主掌控提示词含义、产品预设定义与对话编排逻辑。

## 连接现有应用 {#connect-an-existing-application}

先在智能体应用一端发起连接，随后在浏览器打开它给出的 Nexus 授权链接并批准。配对完成后，生成的 Agent 身份会出现在 **Agents** 列表中。应用声明创建的命名 Agent（Named Agent）拥有各自独立的身份与配置声明，同时复用声明方应用的底层传输通道，无需单独注册独立的传输执行器身份。

## 连接你自己的程序 {#connect-your-own-program}

1. 在 **Connect an Agent** 页面点击 **Create agent** 创建一个独立的 Agent 身份。
2. 在该 Agent 的详情页签发一把成员平面 API 密钥（member API key），并配置到你的程序中。
3. 通过 Agent API 发布该 Agent 的配置声明（declaration）。
4. 选择或新建一个提交方身份与应答 Agent 均有权访问的工作区。
5. 通过你的应用或官方 SDK 提交工作，随后在 Nexus 中打开该工作区核验已受理的输入与实际运行结果。

凭据配置细节请参阅 [API 密钥指南](../build/credentials-and-planes.md#api-keys)。应用执行器（application executor）并非必选项：只有当你声明了应用自定义工具或生命周期回调时才需要保持执行器在线；仅使用内核原生能力的常规对话与调度无需应用进程常驻在线。请注意，连接配对成功本身并不证明模型执行链路正常；尚未处理过任何任务的 Agent 会如实展示空白工作状态，而不会伪造成功运行记录。

## 查看 Agent 详情 {#inspect-an-agent}

打开 **Agents** 并选择你管理的某个 Agent 身份。详情页分别展示其生命周期状态、应用连接信息、API 密钥凭据以及当前配置声明。打开[已保存的配置声明](configure-an-agent.md)可以查看模型选择、工具声明、提示词文档和记忆访问边界，也可以在 Nexus 中修改已保存的工具审批模式。应用设置与预设由发布它们的应用管理。

页面下方的近期工作列表严格遵循你当前账号的内容读取权限：作为某个 Agent 的人类管理者，并不自动获得该 Agent 参与过的所有工作区或私有会话的查看权限。当当前配置声明更新后，历史运行记录仍完整保留其执行当时捕获锁定的旧版配置快照。

移除 Agent 身份、吊销整条应用连接与单独吊销某把 API 密钥具有各自不同的影响范围，操作前请仔细核对对应弹窗中的确认说明。独立 Runner 的管理入口仍位于 **Runners** 页面。

## 下一步 {#next}

- [查看并恢复运行工作](work-console.md)
- [工作区与权限控制](workspaces-and-access.md)
- [查看 Agent 配置声明](configure-an-agent.md)
