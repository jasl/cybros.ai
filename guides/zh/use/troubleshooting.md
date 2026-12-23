# 故障排查

排查问题时，建议先从 `rho status`、`rho doctor --strict` 以及相关渠道或插件的状态子命令入手；在默认 Docker 套件中，`./cybros status` 与 `./cybros logs rho` 覆盖了整套组合环境。在重新提交疑似卡住的任务前，请先打开对应会话检查是否存在挂起等待人工处理的追问、工具审批或执行失败提示。

| 故障现象 | 排查与处理步骤 |
| --- | --- |
| 跳过了首次浏览器引导配置 | 打开 rho 页面地址并点击 **Connect to Nexus**；忘记地址时可运行 `./cybros instructions` 重新打印访问地址与引导步骤。 |
| 首次登录授权尚未走完 | 在同一个浏览器标签页内完成账号创建与应用授权批准；若使用设备码登录，请在完成初始化后点击 **Continue after setup** 并批准屏幕显示的设备码。 |
| 终端可选配置向导中途取消 | 重新运行 `rho setup` 或 `./cybros setup`，此前已保存的步骤不会丢失。 |
| Nexus 或 rho 健康检查未通过 | 运行 `./cybros status` 与 `./cybros logs`；如需单独查看某个服务日志，可执行 `./cybros logs nexus` 或 `./cybros logs rho`。 |
| 提示没有可用的文本模型 | 在 rho 左侧边栏的 **Nexus** 管理面板或 Nexus 后台中，依次检查供应商是否已启用、凭据是否有效、模型可见性开关是否打开、限额配置及工具调用能力声明；也可运行 `rho setup model` / `./cybros setup model`。模型单价字段可以留空不设。 |
| 需要更换默认模型 | 在浏览器的 **Settings › Defaults › Default model** 中修改，或运行 `rho setup model` / `./cybros setup model`；运行中的守护进程会立即应用更改。 |
| 连接缺失、未完成或已被吊销 | 运行 `rho connect` 或 `./cybros connect`，按终端提示走完浏览器授权流程。 |
| 登录请求或设备码已过期 | 回到 rho 页面重新发起一次新的 Nexus 登录。 |
| Nexus 授权已过期或被后台吊销 | 打开已保存的 rho 地址，再次点击 **Connect to Nexus** 重新授权。 |
| 局域网其他设备的浏览器打不开打印的链接 | 检查已保存的公开访问源（public origins）、服务监听绑定地址以及宿主机防火墙规则；详见[部署拓扑](../operate/deployment-layouts.md)。 |
| 智能体一直处于等待状态 | 打开该会话，回答挂起的追问、处理待决的工具审批，或查看卡片报告的任务失败原因。 |
| 在 Runner 中找不到本地项目文件 | 检查当前选中的 Runner 与容器目录挂载（bind mount）配置；容器化部署中的路径均指容器内部的文件系统路径。 |
| Telegram 需要更新 Token 或访问白名单 | 在 **Settings › Connections** 中更新共享 Bot Token，或在对应 Bot 的 **People and groups** 卡片中修改允许的用户与群组（也可在 Telegram 目标会话内发送 `/access` 与 `/ignore`）；原有的绑定路由、消息偏移量（offset）与待投递队列均会完整保留。 |
| 套件配置已保存但健康检查失败 | 先执行 `./cybros logs rho` 查看具体报错，修复后运行 `./cybros up`。 |
| 套件加密密钥文件丢失 | 启动前请务必从部署备份中还原原始的 `secrets.env`；针对已有数据库切勿重新生成新的替代加密密钥，否则已加密存储的凭据将无法解密。 |

交互式安装与带 `--yes` 的非交互式套件安装最终打印的浏览器初始化步骤完全一致；若安装时加了 `--no-start`，请先执行 `./cybros up` 启动容器后再打开页面。重复运行安装脚本会自动保留已有的 `.env`、`secrets.env` 及本地 Compose 自定义配置。

## 宿主机连接与首次请求排查 {#host-connection-and-first-request}

请确保执行 `connect`、`server`、`settings` 与 `run` 时使用同一个 `RHO_HOME`（默认路径为 `~/.rho`）。完整标准流程请参阅[连接宿主机安装的 rho](../get-started/connect-a-host-installation.md)。

### 设置文件格式不受支持 {#unsupported-settings-format}

报错 `unsupported settings format; reconfigure this rho installation` 表示现有的 `settings.json` 与当前版本的 rho 不兼容（预发布阶段旧版核心设置格式不支持自动平滑迁移）。

请先停止 `rho` 守护进程或托管它的系统服务，然后将旧设置文件移走备份：

```sh
rho_home="${RHO_HOME:-$HOME/.rho}"
mv "$rho_home/settings.json" "$rho_home/settings.json.backup-$(date +%s)"
```

重新启动 rho 以自动生成当前格式的新设置文件，随后再次运行 `rho setup` 重新选择常用配置。该操作会重置核心设置与各插件覆盖项（包括已保存的插件专属凭据，请妥善私密保管移走的备份文件）；主目录绑定、Agent 连接凭据以及工作目录中的业务文件均完好保留。请勿手工强行篡改原 JSON 文件里的版本号字段——其内部结构本身可能也已不再兼容。

### 连接被拒绝（Connection refused） {#connection-refused}

报错 `Errno::ECONNREFUSED` 表示向目标地址发起 TCP 连接时没有任何服务监听接收。若 Nexus 运行在本机 `3000` 端口，可先执行：

```sh
curl -I --connect-timeout 3 http://127.0.0.1:3000
```

只要能收到任意 HTTP 响应头（包括跳转到登录页的 `302` 重定向），即确认 Web 服务本身网络可达；否则请先启动 Nexus 或修正其监听地址与端口。在本地源码开发环境中，请在 `nexus` 目录下运行 `bin/dev` 并保持前台运行——它会一并启动执行请求所必需的后台队列 Worker 与模型执行器。

当前版本的 rho 会将 HTTP `localhost` 自动规范化为 `127.0.0.1`，因此仅监听 IPv4 的 Nexus 服务使用这两种写法均可正常连通。如果较早安装的旧版 rho 将这两种写法视为不同实例而拒绝混用，请执行升级并重启守护进程。更换为其他不同的 Nexus 地址则仍需使用新的 `RHO_HOME`；详见[命令行参考](../reference/cli.md)。在 Docker 容器内部，`127.0.0.1` 回环地址指向容器自身，请改用从该容器内部实际可达的 Nexus 网络地址。

如果 `curl` 访问 Nexus 正常响应，但执行 `connect` 仍报连接被拒绝，请先查看 `rho status` 与 rho 日志确认具体是哪一个端点连接失败，切勿盲目改动 Nexus 的监听配置。

### 浏览器控制台页面不可用 {#console-page-unavailable}

执行 `rho console --open` 报错 `This daemon serves no console page`，说明当前守护进程仅启动了控制 API 而未托管浏览器前端页面（单凭存在本地监听端口并不代表 WebUI 已启用）。

请运行 `rho extensions list` 检查列表中的 `rho.webui`：若处于已禁用状态，执行 `rho extensions enable rho.webui` 即可；若列表中根本不存在该插件，请在运行 rho 的 Ruby 环境中执行 `gem list --local '^rho-webui$'` 检查是否已安装——请将 `rho-webui` gem 与 `rho` 一并安装，或直接使用官方[宿主机安装脚本](../get-started/connect-a-host-installation.md)，然后重启 `rho server`。如果安装后重启仍未出现在扩展列表中，说明还需同步升级 `rho` 本体版本。

同时请确认部署配置中的 `api_only` 为 `false`，且环境变量 `RHO_API_ONLY` 未设置或为 `false`，并检查 `rho extensions list` 中是否报告了插件就绪错误。待插件激活且页面托管开启后，再次执行 `rho console --open` 即可在当前守护进程端口打开控制台。

### 成员凭据不可用 {#member-credential-unavailable}

报错 `The member credential is not available` 表示当前运行中的守护进程没有可用于发起请求的 Agent 成员凭据。请先运行 `rho status` 检查状态——守护进程本身在运行并不代表已完成配对连接。请重新执行 `rho connect`，走完浏览器或设备码授权批准，等待终端明确打印 **Connected** 或 **Connected as …** 后再重试请求；若连接步骤本身报错，请先解决连接错误。

### 未选择模型 {#model-selection-required}

报错 `Select a default model or a model for this request` 表示既未配置默认模型，也未在本次请求中显式指定模型。请先运行 `rho models --workload text_generation` 获取可用列表，再携带精确的模型标识符执行 `rho run "Say hello" --model provider/model`；如需将其永久保存为默认模型，请运行 `rho settings '{"default_model":"provider/model"}'`（将 `provider/model` 替换为列表中的真实标识符），运行中的守护进程会立即应用该默认设置。如果模型列表为空，请先前往 Nexus 配置供应商凭据并开启模型可见性；详见[模型与供应商配置](../operate/models-and-providers.md)。

在向外贴出或分享日志前，请务必脱敏移除其中的密钥凭据、私密初始化链接、私有提示词及敏感文件内容。

套件安装与连接恢复请参阅[安装默认套件](../get-started/install.md)；系统服务托管、目录路径与网络绑定配置请参阅[部署拓扑](../operate/deployment-layouts.md)；升级异常恢复请参阅[状态监控、日志与升级](../operate/status-logs-upgrades.md)。
