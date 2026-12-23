---
title: "安装默认 Docker 套件"
description: "在个人服务器、NAS、Linux 主机或 macOS 上一键部署 PostgreSQL、Nexus 与默认智能体 rho，完成账号初始化与模型配置。"
---

# 安装默认套件

组合 Docker 套件会在同一台宿主机上安装并启动 Nexus、PostgreSQL 以及完整的默认智能体 **rho**。rho 在同一个应用连接上同时提供智能体与容器内置 Runner 工具执行环境。支持 Linux（`amd64` / `arm64`，含支持 Docker Compose v2 的群晖、TrueNAS、Unraid 等 NAS 系统）与 macOS Docker Desktop，宿主机无需安装 Ruby 或 Node.js。

## 环境要求

- 已安装并正在运行的 Docker 与 Compose v2（安装脚本会自动检查，绝不执行 `sudo` 或擅自改动系统 Docker）。
- `curl`。

## 运行一键安装脚本

```sh
curl -fsSL https://raw.githubusercontent.com/jasl/cybros.ai/main/install/stack/install.sh | sh
```

安装向导会依次询问：

1. **安装目录** — 配置与持久化数据统一保存在此处，默认为 `~/.local/share/cybros`（在 NAS 上建议通过 `--dir` 指定存储池持久路径）。
2. **访问方式** — 仅本机使用（`127.0.0.1`），或作为家用服务器 / NAS 供局域网内其他设备访问（输入浏览器将访问的主机名或 IPv4 地址）。
3. **端口** — Nexus 默认 `3300`，rho 默认 `7777`（可选交互式 WebRTC 终端默认映射 UDP `49160–49200`）。
4. **确认预览** — 核对目录与访问地址后开始拉取镜像、初始化数据库并等待健康检查通过。

::: tip 命令行选项
使用 `--dir DIRECTORY` 指定安装路径；在非交互终端传入 `--yes` 直接采用默认值；传入 `--no-start` 仅生成配置而不拉取镜像（稍后运行 `./cybros up` 启动）。重复执行安装器会保留已有的 `.env`、`secrets.env`、`compose.yaml` 与管理脚本。
:::

## 创建首个管理员账号并连接 rho

在浏览器打开安装脚本输出的 rho 地址，点击 **Connect to Nexus**。如需再次查看地址与步骤说明：

```sh
cd "$HOME/.local/share/cybros"
./cybros instructions
```

1. rho 会跳转至 Nexus 登录授权页。首次启动的全新实例会先引导你创建首个管理员（Owner）账号并保持授权请求挂起，默认无需额外的终端安装密钥。
2. 创建管理员账号（默认计费单位为 `USD`，如需其他单位请在表单展开 **Advanced options**，创建后不可更改）。Nexus 会自动为你登录并继续授权流程。
3. 点击批准（Approve）连接 rho。该操作会将此 rho 实例及其内置 Local Runner 绑定到你的账号名下，随后自动跳回 rho 页面（默认无需独立解锁密码，后续可在 **Settings › General › Opening this page** 中按需设置）。
4. 当尚未配置可用文本模型时，rho 首页会显示配置提示。点击 **Open Nexus model settings**（或点击左侧边栏底部的 **Nexus**），直接在内置管理面板中配置供应商 API Key、Codex 订阅授权、OpenRouter 或本地免密模型端点，并开启模型可见性。详见[模型与供应商配置](../operate/models-and-providers.md)。
5. 若启用了多个模型，可在 **Settings › Defaults** 中指定默认模型（**Default model**）与有序故障转移列表（**Fallback models**）。现在即可新建会话开始使用。

## 命令行检查状态

```sh
./cybros status
./cybros rho status
./cybros rho models --workload text_generation
```

健康检查与模型列表查询不会产生付费模型请求；你的第一条真实对话才是完整链路验证。

## 配置与数据归属

| 状态内容 | 归属位置 |
| --- | --- |
| 模型供应商密钥、订阅授权与模型可见性 | Nexus 数据库 |
| Agent 与 Runner 连接凭据、实例身份 | rho 主目录（`data/rho/home`） |
| 默认模型、页面解锁方式与插件配置 | rho 私密 `settings.json` |
| 会话历史、记忆集合、定时任务与预算账本 | Nexus 数据库 |
| 工作区代码文件与项目依赖 | 所选 Runner 的工作目录（容器默认为 `/home/runner`，对应宿主机 `data/rho/work`） |

## 下一步

- [认识第一个智能体：rho](../use/index.md)
- [首次 CLI 对话演练](first-conversation.md)
- [交给 Agent 自动安装](install-with-an-agent.md)
- [部署拓扑（NAS / 家用机 / VPS）与 Dokploy](../operate/deployment-layouts.md)
- [构建自定义 Agent](build-an-agent.md)
