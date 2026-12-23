# 代码编辑器（ACP）

rho 原生支持 Agent Client Protocol（ACP）。支持 ACP 的代码编辑器（如 Zed 等）会直接拉起 `rho-acp` 可执行程序，并通过标准输入输出（`stdin` / `stdout`）以 JSON-RPC 协议通信；`rho-acp` 内部通过与浏览器页面完全相同的守护进程核心来打开会话、发送轮次并中继追问与工具审批。会话本身的所有权归守护进程与 Nexus，编辑器子进程只负责协议桥接与展示。

## 启动配置 {#run-it}

将编辑器的 ACP 智能体启动命令指向已安装的 `rho-acp` 可执行文件：

```
rho-acp [--mode bypass|ask|rules] [--model MODEL] [--runner EXECUTOR_ID]
```

上述命令行参数用于设定新建编辑器会话的初始默认值：审批模式（`bypass` 是 rho 自身默认姿态；希望在编辑器内弹窗确认所有高敏操作的客户端可传入 `--mode ask`）、默认模型（未指定时沿用当前 `RHO_HOME` 保存的默认模型），以及负责执行该会话工具的目标 Runner。

针对支持终端鉴权引导步骤的编辑器，可执行 `rho-acp connect` 在纯标准输入输出上跑完配对授权仪式：命令会打印设备码与身份信息，连接成功后以状态码 `0` 退出；若当前主目录此前已完成连接，则会立即以 `0` 退出。

## 会话内能力 {#in-the-session}

- 每个编辑器会话一一对应 Nexus 中的一个持久化会话（Conversation）；对话轮次、流式生成的回答、工具执行结果与产物文件均通过 ACP 协议实时回传。
- 编辑器可将 PDF 文档作为 ACP 内嵌资源（`mimeType: "application/pdf"` 配合 Base64 编码的 `blob`）直接发给智能体，单个解码后的 PDF 文件上限为 16 MiB。Nexus 会将原始字节流保存为会话附件，具体如何解析读取取决于当前所选模型的能力。详见 [PDF 输入与模型能力限制](../reference/agent-api/uploads.md)。
- 智能体发起的结构化追问与工具审批请求会直接转发并唤起编辑器原生的权限确认提示框。
- 协议会话配置中提供 `code_mode` 开关（可选 `on` 或 `off`），恢复历史会话时会自动重新加载已保存的选择。全局默认设置仅决定新建会话的初始状态，不会改动已有会话。
- 关闭编辑器或退出 `rho-acp` 进程仅会释放当前会话的前端实时连接，Nexus 内核中正在运行的轮次会继续后台跑完并完整保存在会话历史中。

## 委托给其他 ACP 智能体 {#delegating-to-other-acp-agents}

独立的 `rho.acp-client` 插件允许 rho 反过来扮演 ACP 客户端角色：运维者配置好的外部 ACP 智能体会注册为可供模型调用的 `delegate_agent` 工具。子智能体在运行过程中发起的所有权限请求都会强制汇入 rho 自身的审批底线（approval floor）接受把关，绝不会被无条件自动放行。该插件默认关闭；如需使用，请前往 **Plugins** 页面启用并配置外部智能体的启动命令。详见[插件、Code Mode 与扩展包](plugins-and-code-mode.md)。

`delegate_agent` 工具的可选参数 `attachments` 接收 Nexus 上传引用（`nexus://uploads/<public_id>`）或上传对象 UUID 列表，可将当前执行器认领上下文有权读取的 PDF 附件转发给声明支持内嵌上下文（embedded context）的外部 ACP 子智能体（单个 PDF 上限同样为 16 MiB）。可下载的委托执行记录附件中会完整记载所转发文件的上传 URI、MIME 类型与解码后字节大小。
