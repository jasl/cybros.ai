# Runner 快速开始

rho 在其应用地址上内置了 Local 执行环境。在组合 Docker 套件中，默认工作目录为 `/home/runner`（对应宿主机上的 `data/rho/work`）；在宿主机直接安装运行时，工具以启动 rho 的操作系统用户身份运行。

## 1. 连接 rho {#_1-connect-rho}

如果使用 Docker 套件，在浏览器打开 rho 页面并完成 **Connect to Nexus** 即可。如果在宿主机上安装运行：

```sh
rho setup --nexus-url https://nexus.example
rho server
```

应用会在同一个 Executor 上同时宣告 Agent 与 Runner 两项服务。当执行策略允许时，当前 rho 实例的主智能体（Main Agent）、Bot 与子智能体（Subagents）均可使用该 Local 环境。其他 rho 实例即使归属同一位人类成员，也无法使用这个 Local 环境。

## 2. 选择工作目录 {#_2-choose-a-working-directory}

新建会话时可使用界面上的工作目录选择器，也可以直接从 CLI 发起：

```sh
rho run 'Create hello.txt containing hello' --dir /absolute/path/to/project
```

如果运行在容器中，请将项目挂载到容器内使用的路径，并赋予 UID 1000 执行工作所需的读写权限。工作目录并非文件系统沙箱。

## 3. 验证执行结果 {#_3-verify-execution}

在所选目录中查看生成的 `hello.txt`。Nexus 接收工具调用并完成寻址投递；rho 在执行器平面认领任务、写入文件并提交结果。浏览器无需与独立执行器建立直接连接。

## 使用独立 Runner {#use-an-independent-runner}

Nexus 通过公开的执行器协议支持独立 Runner。目前官方没有单独可部署的第一方独立 Runner 应用；已发布的 rho 镜像与 `rho server` 运行的都是完整的 rho 应用，而 `rho-env` 是可嵌入的 Ruby 执行库，并非独立守护服务。

如需在多个应用之间共享同一套执行环境，请部署你自己的执行器实现并完成设备码连接。其人类管理者批准时默认授予 `user_private` 范围；账户所有者（Owner）或管理员在首次注册批准时可选择 `account_wide`。连接完成后，在 rho 中选择该 Runner 的 UUID：

```sh
rho runners
rho runners use RUNNER_ID
```

保存的选择会对之后新建的会话生效。已受理的任务会保留其原始目标地址，切换执行环境不会自动迁移或拷贝文件。

## 下一步 {#next}

- [部署 Runner](deploy.md) — 了解运行环境部署方式与分配范围（assignment scope）
- [工具定义与服务宣告](tools-and-announcements.md) — 了解执行器宣告契约
- [收件箱认领与结果提交](claims-and-results.md) — 了解如何实现执行器工作循环
