# Runners 与工具提供方

Runner 是执行环境的投递地址。它提供绑定在具体机器上的工具——文件读写、Shell 命令、进程管理、浏览器、MCP 服务器——并在文件实际所在的位置（工作站、服务器或容器）执行它们。工具提供方（tool provider）采用完全相同的协议，区别在于它从共享池中按工具名称提供服务，而非绑定某个特定机器环境。

独立 Runner 与工具提供方统称为**执行器（executors）**：它们持有传输凭据（transport credential），宣告自身提供的服务，并从各自的收件箱中领取工作。这类注册身份不是账户成员，也不会获得成员凭据。Agent 应用同样可以在其现有的 Executor 地址上兼任 Runner 角色；其独立的成员凭据则始终留在成员平面上。

## 在你的 Agent 中实现 Runner {#implement-a-runner-in-your-agent}

任何能够调用执行器 HTTP 协议的语言，都可以在自有 Agent 应用中实现 Runner 服务。Nexus 既不依赖 `rho`，也不依赖 `rho-env` Ruby gem。应用自行决定工具集与执行机制；Nexus 负责任务寻址、排他认领、审批拦截与结果结算。

1. 通过 [Agent 连接流程](../build/credentials-and-planes.md)连接你的 Agent，获取该应用的 Executor 传输凭据。
2. 在该地址上同时[宣告](tools-and-announcements.md) `services.agent` 与 `services.runner`（即使 `agent` 下的工具列表为空，也必须保留 `agent` 键），并将环境工具放入 Runner 服务下。
3. 使用该传输凭据消费共享[收件箱](claims-and-results.md)。按任务投递的目标角色与工具名进行分发，并在处理程序中实现认领、取消感知、截止时间续期与结果提交。
4. 将应用的具象 Executor UUID 作为目标导入这些 Runner 工具。仅发布宣告本身不会自动将其选入某次执行。

这种内置服务复用了应用现有的地址与传输生命周期，不会创建独立的 Runner 注册身份或第二套凭据体系。所属的 Agent 及其下符合条件的命名 Agent 可以使用它；其他应用即使归属同一位人类成员也无法使用。详见 [Executor 契约](../reference/agent-api/executor.md#agent)。当多个应用需要共享同一个执行环境时，请选择部署[独立 Runner](deploy.md#identity-and-scope)。

rho 基于 `rho-env` 中的 `Rho::Env` 实现了这一契约，并将其内置环境称为 **Local**。该 gem 提供了可复用的执行原语，由 `Rho::Env::Executor` 驱动收件箱循环；完整的 rho 应用负责凭据管理、连接生命周期与环境选择。目前官方没有单独可部署的第一方独立 Runner 应用，其他应用可以嵌入该库或自行按协议实现。

## 天生纯出站被动架构 {#passive-by-construction}

Runner 只主动向外拨号，绝不接受外部连入。它可以部署在没有任何公网地址的内网环境中，因为 Nexus 中的任何组件都无需反向连接它：

- **执行器平面是它唯一持有的权限平面。** 收件箱读取、任务认领与结果提交全部通过传输凭据完成。
- **所能提供的能力完全由服务宣告注册。** Nexus 只会根据宣告向 Runner 投递调用，因此收件箱中出现的每一条任务都是它自己宣告过的工具。
- **HTTP 收件箱负责可靠恢复待处理工作**；实时推送（`work_available`、`work_canceled`）仅用于降低延迟，不包含任何可执行负载。
- **认领即拉取负载。** 认领成功后会直接返回完整的可执行任务行，因此正常路径是“收到推送 → 认领 → 执行 → 提交”，全程甚至无需列举收件箱。收件箱列表则是唯一事实来源与断线恢复路径。

如果你曾为托管 Agent 平台运行过自托管沙箱 Worker，两者的拓扑形态完全一致。

## 内核与执行环境分离 {#kernel-and-environment-are-separate}

Nexus 从不执行任何 Shell 命令，也从不触碰任何本地文件。轮次驱动器决定“要调用工具”，审批阶段决定“是否允许执行”；至于“如何执行”，则由 Runner 在其所在机器上、以自身操作系统权限完成。工作目录、子进程、本地文件、浏览器会话与 MCP 服务器进程都属于执行器本地状态。工作目录只是工具的起始路径，而非安全沙箱：请根据实际任务为 Runner 配置恰当的宿主机权限与目录挂载。

正是这种职责切分，使得单次运行（Run）可以跨多台 Runner 协同工作（例如同时使用一台笔记本电脑和一台编译服务器），每个任务各自记录目标地址，同时也让内核完全无需理解 `bash` 的具体语义。

## Runner 在一次运行中的职责 {#what-a-runner-does-for-a-run}

| 阶段 | 实现机制 |
| --- | --- |
| 声明工具能力 | `PUT /agent_api/v1/executor/announcement`：工具名称、副作用画像（effect profiles）、可选输入 Schema、环境信息与可按需加载的技能文档（skills） |
| 被选中为目标 | 通过会话的默认 Runner，或工具声明中显式指定的目标地址 |
| 接收工具调用 | 投递至其 UUID 的收件箱行，同时冻结该次运行所代表的 Agent 权限主体 |
| 执行任务 | 排他认领该行，运行本地工具，并在需要时延长截止时间 |
| 提交应答 | 提交单次写入（write-once）结果：文本内容、可选结构化内容，以及指向捕获产物的资源链接 |
| 记录副作用 | 每次已认领的写入按 Runner 独立记录，以便回退（rewind）时能分别恢复各台 Runner 的检查点 |

需要人工确认的工具会在 Nexus 内暂停，而非阻塞在 Runner 上：审批阶段会在调用投递之前将其挂起，Runner 只会看到已获批准的调用。

## 本地执行并发容量 {#local-execution-capacity}

rho 的 Runner 会在认领任务前预留本地启动容量。扩展插件还可以跨多个工具共享同一个本地资源并发上限：

```ruby
api.register_tool(DeviceWrite, resource: "shared_device", concurrency: 1)
api.register_tool(DeviceRead, resource: "shared_device", concurrency: 1)
```

未声明专属资源的工具使用常规工作池。当某项本地资源已满时，对应任务会保持未认领状态，从而让共享硬件设备操作自动串行化，而互不干扰的文件与进程工具仍可并行推进。共享同一资源名的所有工具必须声明相同的正整数并发上限。该元数据仅保留在执行器本地，既不属于执行器宣告内容，也不是 Nexus 内核锁。

本地资源许可会一直持有到处理程序及结果钩子完全退出为止，即便取消信号或超时已提前将控制权交还给调用方也是如此。rho 会在工作池重建替换时跨池保留这些许可。当繁忙准入释放出容量或执行器套接字重连时，都会唤醒同一轮分页收件箱扫描；若实时通知丢失，周期性 HTTP 轮询恢复仍会兜底推进。

## 本节指南目录 {#pages-in-this-section}

- [快速开始](quickstart.md) — 使用默认套件内置 Runner，或在宿主机上运行 Runner
- [部署 Runner](deploy.md) — 宿主机、容器、局域网设备与多 Runner 协同
- [工具定义与服务宣告](tools-and-announcements.md) — Runner 宣告的内容以及运行如何导入工具
- [收件箱认领与结果提交](claims-and-results.md) — 执行器收件箱协议详解
- [产物捕获与按需读文件](captures-and-files.md) — 发布输出文件与按需读取字节流
- [工具提供方](tool-providers.md) — 通过连接池按名称提供工具服务
- [安全模型](security-model.md) — Runner 可见范围、Nexus 存储边界与各方安全职责
- [监控与故障排查](monitor-and-troubleshoot.md)
