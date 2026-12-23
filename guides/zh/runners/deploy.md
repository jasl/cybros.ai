# 部署 Runner

Runner 直接使用其部署所在的操作系统环境：宿主机、容器或虚拟机负责提供文件、依赖项与隔离边界。请先根据工作负载选择合适的运行环境，再将其接入 Nexus。

## 运行环境选型 {#where-to-run-it}

| 运行环境 | 部署方式 | 说明 |
| --- | --- | --- |
| 默认套件中的 rho 容器 | 完整的 rho 应用 | `/home/runner` 映射至宿主机 `data/rho/work` |
| 宿主机上的 rho | 运行宿主机安装器，随后启动 `rho server` | 工具以启动 rho 的宿主机用户身份运行 |
| 独立容器中的 rho | 官方发布的 rho 镜像 | 包含自有 Local 环境的完整应用；以无 `sudo` 权限的 UID 1000 运行 |
| 独立 Runner | 你自行实现的执行器程序 | 使用公开执行器协议与传输凭据接入 |

`rho-env` 是用于嵌入工具集、目录编排与执行循环的 Ruby 库，本身不包含独立守护进程或连接命令。官方发布的 rho 镜像始终运行完整的 rho 应用，其内置 Local 环境无法共享给其他应用。如需跨应用共享执行环境，请自行实现独立 Runner，或使用支持[执行器契约](claims-and-results.md)的实现。

官方 rho 镜像预装了常用语言工具链、Chromium、文档转换工具、字体及 Python 文件处理库；启用 Browser 插件即可暴露浏览器自动化工具。关于宿主机与容器的详细启动命令，请参阅[部署拓扑](../operate/deployment-layouts.md)。

## 通过控制台连接 {#connect-through-the-console}

在 Nexus 控制台打开 **Runners → Connect runner**，查看部署指引与设备码入口。在已部署的程序中发起连接，随后打开输出的验证链接或输入设备码。浏览器端批准后，程序会自动拉取并保存凭据。点击 **Refresh connection status**，再点击 **View Runner** 即可查看该具象地址的详情。请注意，连接完成本身并不证明程序当前在线或工具已成功执行过。

如果使用 API Key 方式配置 rho，请签发应用的成员密钥与执行器密钥，并参照 [API 密钥配置指南](../build/credentials-and-planes.md#api-keys)同时导入这两把密钥。其内置 Runner 服务复用同一个应用地址与传输密钥。

## 身份与共享范围 {#identity-and-scope}

Runner 的逻辑注册键由所属账户（Account）、人类管理者（Human manager）与注册标识符（registration identifier）共同组成。注册标识符在同一安装实例内保持稳定；`RHO_DISPLAY_NAME` 仅修改显示名称。分配范围（assignment scope）控制哪些 Agent 可以发现并使用该 Runner：

| 范围 | 可使用的 Agent |
| --- | --- |
| `user_private` | 由该 Runner 的人类管理者所托管（steward）的 Agent |
| `account_wide` | 当前账户下所有符合条件的 Agent |

rho 在其应用 Executor 上宣告内置 Local Runner 服务，Local 会解析为该应用自身的 UUID。当执行策略允许使用 Runner 工具时，该 rho 的主智能体、Bot 与子智能体均可使用它；其他应用即使归属同一位人类成员也无法发现或使用它。Agent 与 Runner 两个角色共享同一套连接生命周期。

独立 Runner 默认采用 `user_private`；所有者或管理员在批准全新注册时可勾选 `account_wide`。当多个应用需要共用同一个执行环境时，请采用独立 Runner 注册形态。

## 状态目录与配置 {#state}

| 路径或设置项 | 用途 |
| --- | --- |
| `RHO_HOME`（镜像内为 `/var/lib/rho`） | 保存设置、实例身份、连接凭据与日志；升级时需保留，切勿在多个实例间共享 |
| `RHO_NEXUS_URL` | 该主目录绑定的 Nexus 地址；首次配对时记录 |
| `RHO_TOOLS_ROOT` | 工具的初始工作目录 |
| 设置中的 `plugins` | 已安装插件的启用状态与配置项 |

主目录属于私密状态。工作区项目文件与 Runner 自身状态彼此独立，请按各自的数据重要程度分别制定备份策略。持久化会话、上传文件、记忆集合与定时任务均归 Nexus 所有，因此单独备份 Runner 主目录并不等同于备份这些业务数据。

## 交互式终端 {#interactive-terminals}

可选的 **Terminal** 插件（`rho.terminal`）在 rho 的 Local 环境上提供仅限操作者本人使用的交互式 Bash 工具。该插件默认关闭，不会向模型宣告，并复用现有的任务认领、截止时间续期与 Stop 生命周期。

官方分发的 Docker 镜像已内置传输辅助程序。若在局域网内运行 Docker 套件：

- 打开 **Plugins → Terminal**，将 **Transport helper** 留空。
- 将 **Advertised IP address** 设为浏览器可访问的 Docker 宿主机局域网 IP（例如 `192.168.1.20`），保存后再启用该插件。
- 默认套件会在 `CYBROS_BIND` 上发布 UDP 端口 `49160–49200`。请将 **First UDP port** 与 **Last UDP port** 保持为该默认范围，并在宿主机防火墙中放行这段 UDP 端口。普通 HTTP 反向代理无法转发此类 UDP 流量。
- 如需改用其他端口范围，请在套件 `.env` 中设置 `CYBROS_TERMINAL_UDP_MIN` 与 `CYBROS_TERMINAL_UDP_MAX`，重建 rho 容器，并在 Terminal 插件配置中填入相同的范围。每个活跃终端连接会占用一个端口；若同时打开大量终端导致端口耗尽，请适当扩大范围。

插件自身管理广播地址与端口设置，安装器则负责管理 Docker 端口映射；任何插件都不会被自动启用。宿主机直接安装的实例可将广播地址留空。当浏览器无法直连已发布的地址与端口时，仍可通过 TURN 中继建立连接。只要任意符合条件的 Runner 宣告了终端能力，界面上就会显示 Terminals 入口；禁用本地插件不会隐藏由其他 Runner 提供的终端。

对于未内置传输辅助程序的安装环境：

1. 进入 `rho-env` 包的 `transport/` 目录，使用其 `go.mod` 声明的 Go 版本编译辅助程序：

   ```sh
   go build -o /absolute/path/rho-webrtc .
   ```

2. 在 Runner 所在机器上配置编译好的可执行文件路径并启用插件：

   ```sh
   rho extensions configure rho.terminal '[{"op":"set","path":["executable"],"value":"/absolute/path/rho-webrtc"}]'
   rho extensions enable rho.terminal
   ```

   rho 浏览器界面中的 **Plugins → Terminal** 编辑的是同一份配置。若缺少可执行文件，插件会报告修复指引，同时不影响其他功能正常运行。仅编译辅助程序时需要 Go 工具链，运行阶段及常规 rho 启动均不依赖 Go。

3. 若无法建立直连，请在 Runner 的 `rho.terminal` → `ice_servers` 中配置你的 TURN 服务。每个条目包含 `urls`（字符串数组）、可选的 `username` 以及只写（write-only）的 `credential`。信令交换走 Nexus，终端字节流则走直连或 TURN 通道。

   若 TURN 服务监听了 TCP，可使用 `turn:relay.example.com:3478?transport=tcp` 走 TCP 接入；或使用 `?transport=udp` 走 UDP 接入。此处的 TCP 指客户端到 TURN 服务器之间的连接，中继分配对端仍使用 UDP。

   若使用基于 TCP 的 TLS，请配置 `turns:relay.example.com:5349?transport=tcp` 并确保 TURN 开启了 TLS 监听。其服务器证书必须匹配 URL 中的主机名并受两端信任；原生辅助程序使用标准的操作系统平台证书校验。上述 URL 不会配置 HTTP 代理。请务必在实际部署的节点之间验证连通性——本地回环中继测试无法证明公网 NAT 穿透或企业代理兼容性。

4. 在提供 WebUI 服务的 rho 实例上单独配置浏览器端 ICE 列表。浏览器侧的 `ice_servers` 由 **Web interface** 插件（`rho.webui`）管理。例如，替换以下占位符并通过现有 CLI 提交完整列表：

   ```sh
   rho extensions configure rho.webui '[{"op":"set","path":["ice_servers"],"value":[{"urls":["turn:relay.example.com:3478?transport=tcp"],"username":"BROWSER_USERNAME","credential":"BROWSER_TURN_PASSWORD"}]}]'
   ```

   默认空列表表示浏览器端不使用任何 ICE 服务器。包含密钥的列表需通过 CLI 编辑，常规设置视图会对凭据做脱敏隐藏。请使用专为已获准浏览器准备的 TURN 凭据，与 Runner 端配置保持独立。rho 通过需鉴权的 `GET /realtime/ice_servers`（带 `Cache-Control: no-store`）下发该列表，绝不会将其嵌入静态 HTML 或写入浏览器本地存储。每次新建对端连接都会读取最新列表，因此修改配置后重连即可生效；读取失败会明确报告连接错误，而不会静默退化为空列表。

   浏览器的 TURN/TCP 与 TURN/TLS 链路已通过真实终端集成测试验证（测试中强制浏览器仅使用 `relay` 候选并连接本地 TURN 监听器；TLS 测试使用信任测试证书的一次性浏览器配置，全程保持证书校验开启）。这些测试验证的是浏览器到 TURN 这一段链路，并不代表在全 UDP 封禁故障、公网证书部署、复杂公网 NAT 穿透或 HTTP 代理环境下自动免检。生产环境浏览器保持标准的全部 ICE 路径自动选择策略，仅使用中继（relay-only）的限制仅存在于测试套件中。

   不受信任的 TURN TLS 证书会阻止中继连接建立。请修正证书链或调整浏览器 ICE 配置，随后关闭并重新打开终端面板。观看端断开期间，终端会继续保留原有的任务与 Shell 进程；只有点击 Stop 才会真正终止终端。经验证的修复路径包括将不受信任的 TLS 端点改为可用的 TCP 端点，且全过程保留原有 Shell 会话不中断。

配置完成后，用户即可从 rho 浏览器页面[打开交互式终端](../use/conversations.md#open-a-terminal)。Shell 运行在 `80×24` 的 PTY 中，启动时不加载用户的 profile 或 bashrc，其内置启动脚本会在 Shell 退出时清理普通后台作业。暂不支持窗口尺寸调整与 Windows PTY。断线重连会替换底层传输通道并保留原 Shell 与原始任务认领，但不会重放历史键盘输入。

## 多 Runner 协同 {#several-runners}

同一次运行（Run）可以同时使用多台 Runner。每条工具声明都将具象 Runner UUID 与服务端工具名同模型可见的调用名分开记录，因此两台不同的 Runner 完全可以各自提供 `read` 工具并以不同的调用名暴露给模型。会话的默认 Runner 仅作用于后续未显式指定目标的工具调用；已受理的任务在等待、审批、重试及历次认领代数切换期间始终保持最初锁定的目标 Runner。修改默认 Runner 绝不会自动拷贝文件或同步项目目录。

## 停止、更新与恢复 {#stop-update-recover}

请为容器预留 30 秒停止宽限期（grace period），以便 rho 优雅终止其管理的进程组。容器环境升级时，请拉取目标镜像并挂载同一状态卷重建容器（在容器内部运行 `rho update` 会被拒绝）。宿主机直接安装环境下，可先用 `rho update --dry-run` 预览变更，再执行 `rho update` 应用更新，最后通过托管 rho 的系统服务管理器重启服务。

`rho status` 用于查看连接状态；`rho doctor --strict` 用于检查本地运行时与外部工具依赖。凭据被吊销或过期后，可执行 `rho connect` 重新配对。详见[监控与故障排查](monitor-and-troubleshoot.md)。
