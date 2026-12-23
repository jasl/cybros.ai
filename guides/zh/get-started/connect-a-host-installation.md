# 连接宿主机安装的 rho

在个人工作站或服务器上直接安装并运行 rho，将其连接到已有的 Nexus 实例——无论是另一台机器上的 Docker 套件 Nexus，还是独立部署的 Nexus 服务。

## 在宿主机安装 rho {#install-rho-on-the-host}

克隆公开仓库并运行宿主机安装脚本。脚本会将便携版 Ruby 及打包好的各组件 gem 安装到当前用户专属目录下，并打印启动器路径与 `PATH` 配置说明。支持 `x64` 与 `arm64` 架构的 glibc Linux 及 macOS。

```sh
git clone https://github.com/jasl/cybros.ai.git
cd cybros.ai
bash install/install.sh
```

安装脚本支持三种配置档（`--profile minimal|full|dev`）：`minimal` 仅安装核心命令行搜索工具（`rg`、`fd`）；默认的 `full` 档位额外包含浏览器 WebUI 页面以及 `jq` 和 `uv`/Python 垫片；`dev` 档位再进一步安装 Node.js、Playwright 与 Chromium，供模型的可选浏览器自动化工具使用。对于编译器、下载工具等脚本不会替你安装的系统前置依赖，脚本会直接打印提示。

## 配对与初始化配置 {#pair-and-configure}

在交互式终端中运行以下命令（将示例地址替换为你的实际 Nexus 地址）：

```sh
rho setup --nexus-url https://nexus.example
```

向导会引导你按需在 Nexus 中创建账号、批准设备码（device code）、配置 Telegram、可选地复用同一次人类 OAuth 登录直接配置模型供应商，并选择保存默认模型。rho 会保存此次终端人类登录会话，方便后续再次运行配置命令。

如果你希望跳过交互向导仅执行连接配对，可改用 `rho connect`。例如连接同一台 Mac 或 Linux 主机 `3000` 端口上的 Nexus：

```sh
rho connect --nexus-url http://127.0.0.1:3000
```

在浏览器或设备码页面完成授权批准，并等待终端输出 **Connected** 或 **Connected as …**。仅启动守护进程本身不会自动建立连接。`rho connect` 仅完成凭据配对；在发送第一条请求前，仍需单独选定可用模型。

请确保所有终端窗口使用同一个 `RHO_HOME`（默认为 `~/.rho`），后续命令会自动读取其中已保存的 Nexus 地址。HTTP 下的 `localhost` 与 `127.0.0.1` 共享同一个地址绑定；详细地址规范请参阅[命令行参考](../reference/cli.md)。若连接失败，请对照[故障排查](../use/troubleshooting.md#host-connection-and-first-request)定位原因。

rho 会在其应用地址上同时宣告内置的 Local Runner 服务，专供该实例自身的 Main Agent、Bots 与 Subagents 使用。独立部署的外部执行器实现则可按照批准的[共享作用域](../runners/deploy.md#identity-and-scope)同时服务多个智能体应用。

## 使用 API Key 连接 {#connect-with-api-keys}

在 Nexus 的 **Agents** 页面创建一个 Agent，并为其签发成员密钥（member key）与应用传输密钥（application key）。rho 的智能体角色与内置 Runner 服务共用这两把密钥。请在密钥首次展示时立即复制保存——Nexus 后续无法再次明文显示它们。

```sh
rho connect --api-key --nexus-url https://nexus.example
```

交互提示会隐藏密钥输入回显。在自动化部署脚本中，可使用 `--api-key-stdin` 从标准输入传入 JSON 格式密钥（字段定义见[命令行参考](../reference/cli.md)）。rho 会校验该应用传输密钥确实归属于所选 Agent，将密钥私密保存，并在后续每次请求中直接使用——无需设备授权审批，也不会触发令牌轮换刷新。

人类管理权限与运行时密钥保持分离。后续在浏览器登录 Nexus 仅授予人类用户权限，不会替换正在运行的 Agent 或 Runner 密钥。执行 `rho disconnect` 会吊销本地已安装的密钥；而在 Nexus 后台新签发一把替代密钥并不会自动吊销旧密钥，除非你显式执行吊销操作。

## 启动并运行 {#run-it}

在一个终端窗口前台启动服务进程，并在同一 `RHO_HOME` 下的另一个终端窗口执行日常命令。已保存的设置变更会在运行中的守护进程上立即生效。

```sh
# 终端 1
rho server

# 终端 2
rho status
rho models --workload text_generation
rho console --open
```

`rho console --open` 会在浏览器打开 rho 的访问地址。选择 **Connect to Nexus** 或 **Use a device code** 建立浏览器会话，随后选择可用模型与 Runner 新建对话即可。Runner 默认使用其配置的工作目录。

执行 `rho status` 时，请同时确认守护进程运行状态与 Nexus 连接状态。如果连接状态显示为未连接（disconnected / not connected），请先完成 `rho connect` 再发送请求——仅存在待就绪的工作区（pending workspace）并不代表配对连接已完成。

从 `rho models --workload text_generation` 的输出中挑选一个 `provider/model` 标识符，替换下方命令中的 `provider/model` 进行快速对话验证：

```sh
rho run "Say hello" --model provider/model
```

若要将该模型保存为后续请求的默认模型：

```sh
rho settings '{"default_model":"provider/model"}'
rho run "Say hello"
```

保存后的设置会立即作用于运行中的守护进程。查询可用模型列表不会发起模型调用；而 `rho run` 会发起真实的模型请求，可能产生计费。若列表中没有任何可用模型，请先通过[模型与供应商配置](../operate/models-and-providers.md)启用模型，然后重新列出模型。

## 长期常驻运行 {#keep-it-running}

`rho server` 默认在前台运行。若需作为持久后台服务常驻，请交由操作系统的服务管理器（如 `systemd` 或 `launchd`）统一托管启动、停止与重启。切勿针对同一个 `RHO_HOME` 同时启动第二个守护进程。

关于绑定非本机监听地址、传输层安全声明、环境变量及独立 rho 容器部署的完整说明，请参阅[部署拓扑](../operate/deployment-layouts.md)。
