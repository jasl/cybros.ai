# 模型、工作区与执行器

决定一场对话如何运行的三个核心维度彼此正交独立：由哪个模型负责作答、会话归属在哪个工作区（Workspace），以及由哪个执行器（Runner）执行底层工具。

```sh
rho models --workload text_generation
rho setup model
rho workspaces
rho runners
```

在默认 Docker 套件中，请在上述命令前加上 `./cybros rho` 前缀；下文示例均直接使用宿主机已安装的 `rho` 命令。

## 模型 {#models}

从 `rho models` 列出的可用模型中选择模型引用，或在浏览器的 **Settings › Defaults › Default model** 中指定。保存后新设置会立即生效，并覆盖初始环境变量 `RHO_DEFAULT_MODEL` 的值；你还可以在同一页面配置按优先级排列的有序回退模型列表（**Fallback models**）。此外，每个 [Agent 预设（Preset）](agent-presets.md)也可以独立指定自己的初始模型与专属回退列表。可用模型目录由 Nexus 统一提供：当你以 Nexus 管理员身份登录时，可直接在 rho 左侧边栏底部的 **Nexus** 页面（`/panels/nexus`）或 Nexus 浏览器控制台中管理供应商凭据、模型发现、可见性开关、上下文上限与连通性测试（详见[模型与供应商配置](../operate/models-and-providers.md)）。模型在目录中显示为可用并不保证上游供应商请求一定成功——真正完成端到端验证的是你的第一轮实际对话。

在终端单次请求中传入 `--model PROVIDER/MODEL` 可临时覆盖默认模型。

## 工作区 {#workspaces}

工作区用于组织管理一组会话及相关的 Nexus 资源。当未指定工作区时，rho 会自动创建并使用专属于当前实例的默认工作区。

```sh
rho workspaces create "Project work"
rho workspaces use WORKSPACE_ID
```

浏览器左侧边栏顶部的切换器控制当前页面所处的工作区，决定左侧会话列表的展示范围以及新建会话的归属位置；而 CLI 命令使用的是 rho 已保存的默认工作区。每个 [Bot](telegram.md#connect-a-bot) 始终在各自绑定的主工作区（Home Workspace）中创建新会话（包括通过 Telegram 触发的新会话）。已有会话永远留在创建它时的原始工作区中，切换当前工作区不会迁移历史会话。如果守护进程启动时显式传入了 `server --workspace` 命令行参数，必须先移除该启动参数后才能持久化保存新的默认工作区选择。当本地尚无已保存的工作区配置时，`RHO_WORKSPACE` 环境变量用于提供初始默认值。

工作区的所有权转移与成员访问权限在 Nexus 中统一管理；详见[工作区与权限控制](../operate/workspaces-and-access.md)。

## 执行器（Runners） {#runners}

Runner 是工具实际运行的机器环境，其工作目录就是该机器上的普通本地文件系统路径。

Runner 列表仅展示当前这个 rho 实例有权调度的执行环境。rho 内置的捆绑 Runner（Local）仅供该实例自身的 Main Agent、Bots 与 Subagent 任务按各自工具策略使用；即使同一个人类账号下管理着第二个 rho 实例，也无法跨实例借用对方的内置 Runner。如果需要在多个实例之间共享同一套机器环境，请部署并[连接独立的外部 Runner](../runners/quickstart.md)。

```sh
rho runners use RUNNER_ID
rho runners use --none
rho set_default_runner CONVERSATION_ID RUNNER_ID
rho env /path/on/local/runner
```

上述默认设置仅对后续新建的会话生效，切换另一个 Runner 不会自动同步或搬运已有文件。传入 `--none` 可清除已保存的外部 Runner 选择，使 rho 恢复使用内置的 Local 环境。

若只需在单次终端请求中临时指定环境，请直接传入 `--workspace`、`--runner` 与 `--dir`，无需改动全局默认设置（其中 `--dir` 指向所选目标 Runner 上的路径）。

单个会话的默认 Runner 仅作用于后续未显式指定目标 Runner 的新工具调用；已经被受理的工具任务始终固定在最初分配的 Runner 上执行。如需将新机器接入平台，请参阅[部署 Runner](../runners/deploy.md)。

当 rho 受理一项工作时所选定的工作目录会随该工作一并持久化记录，即便 Runner 中途重启也不会丢失；修改默认目录仅影响未来的新请求。如果选定的目录被删除或无法访问，工具调用会明确报错失败，而绝不会静默退回到其他目录凑合执行。针对远程 Runner 指定的工作目录必须是该 Runner 上的绝对路径。工作目录的作用仅仅是为相对路径提供基准起点，它本身并非文件系统安全沙箱。
