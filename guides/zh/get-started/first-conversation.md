# 首次对话演练

将 rho 连接到 Nexus、保存默认模型、启动守护进程并发送第一条终端请求。本演练基于本地源码检出环境，假定 Nexus 已在 `http://localhost:3000` 运行且已配置好至少一个模型供应商。

## 进入 rho 目录 {#open-the-rho-directory}

从代码仓库根目录执行：

```sh
cd agents/rho/rho
bundle install
```

后续命令均在此目录下运行。如果你使用的是[宿主机安装脚本](connect-a-host-installation.md)，请将下文中的 `bundle exec exe/rho` 直接替换为 `rho`。

## 保存默认模型 {#save-the-default-model}

```sh
bundle exec exe/rho setup --nexus-url http://localhost:3000
```

如果是全新的 Nexus 实例，请先访问 `http://localhost:3000/setup` 创建首个所有者（Owner）账户；若你的部署启用了安装密钥，请按提示输入。如果 rho 尚未完成配对连接，请跟随向导依次完成登录与设备授权审批。

以下示例保留已有的登录状态，跳过 Telegram 与模型供应商配置，并从可用列表中选择一个默认模型：

```text
Keeping the existing rho and Nexus login.
Set up Telegram messaging? (y/n) [y]: n
Configure a model provider as a Nexus administrator? (y/n) [y]: n
Default model
  1. deepseek/deepseek-flash
  2. deepseek/deepseek-v4-pro
Choose a number [1]: 1
Default model saved: deepseek/deepseek-flash
Availability was checked without making a paid model request.
Configuration saved. A running rho applies changes immediately; otherwise start it with `rho server`.
Check `rho status`, then try `rho run "Say hello"` (a normal, potentially billed model request).
```

你看到的模型列表取决于当前 Nexus 的配置。如果列表为空（没有可用模型），请先按照[模型与供应商配置](../operate/models-and-providers.md)启用模型，再重新运行 `setup`。

## 选择会话模型与标题模型 {#choose-conversation-and-title-models}

完成初始化后，若想查看并调整模型设置，可先列出当前对 rho 可用的模型：

```sh
bundle exec exe/rho models
```

输出示例：

```text
deepseek/deepseek-flash  text_generation
deepseek/deepseek-v4-pro  text_generation
kimi_code/k3.1-pro  text_generation
```

请选用你自己列表中的模型引用标识。以下示例将 Kimi 设为默认对话模型，并将 DeepSeek Flash 设为自动生成会话标题的模型：

```sh
bundle exec exe/rho settings '{"default_model":"kimi_code/k3.1-pro","conversation_title_model":"deepseek/deepseek-flash"}'
bundle exec exe/rho settings
```

第二条命令会打印已保存的配置。确认其中 `default_model` 为 `kimi_code/k3.1-pro`、`conversation_title_model` 为 `deepseek/deepseek-flash`，其余未指定的配置项均原样保留。若 rho 守护进程正在运行，更改会立即生效。`settings` 命令的完整语法请参阅[命令行参考](../reference/cli.md)。

## 检查守护进程状态 {#check-the-daemon}

```sh
bundle exec exe/rho status
```

刚完成 `setup` 时，状态输出通常类似：

```text
nexus:     http://localhost:3000
instance:  b3597805
daemon:    not running
state:     connected (no daemon running)
```

连接凭据虽已保存，但 `setup` 本身不会启动后台守护进程。此时直接发送请求会报错退出：

```sh
bundle exec exe/rho run "Say hello"
```

```text
rho run: no local daemon is running; start one with `rho server`
```

## 启动 rho {#start-rho}

在第一个终端窗口中前台启动守护进程并保持运行：

```sh
bundle exec exe/rho server
```

启动日志会打印本地监听地址与工作目录。例如：

```text
rho 0.1.0 listening on http://127.0.0.1:56588 (active)
console: open it with `rho console`
announcement: /home/user/.rho/tmp/announcement.json
log:  /home/user/.rho/log/rho.log
work: /home/user/.rho/work
```

打开第二个终端窗口，进入同一个 `agents/rho/rho` 目录（保持相同的 rho 主目录），再次查看运行状态：

```sh
bundle exec exe/rho status
```

确认输出中包含 `daemon: running`、`state: signed in`、正在提供工具的 Runner 以及你刚才选定的默认模型。本例中的关键字段如下：

```text
daemon:    running at http://127.0.0.1:56588 (pid 10401)
state:     signed in
runner:    01a15402-bea1-7ff5-9bad-08c233df9bae serving 22 tools (socket connected, swept 7)
  member: live
  executor_transport: live
workspace: dedicated rho on workstation.local (01a15405-04ed-7c0e-aa4d-4d453e082dd6)
model:     kimi_code/k3.1-pro
fallback:  none
```

实际端口号、UUID、主机名、文件路径及工具数量因安装环境而异。

## 发送第一条请求 {#send-a-request}

在第二个终端窗口中执行：

```sh
bundle exec exe/rho run "hello"
```

这会发起一次真实的模型推理请求，可能会产生供应商计费。执行成功后，终端会输出会话、轮次与 Run 的公开 ID，流式打印回复内容，并以 `status: completed` 结束：

```text
conversation: 01a15405-99b8-7e24-a97b-2e2eb71d0de2
turn:         01a15405-9cb5-7ad5-8a37-6bb55363ec50
run:         01a15405-9d00-728b-9205-26da2101ef07
adaptations:  default (gem)
  running        r1
  │ hello
  │
  │ I'm here and ready. Anything you'd like me to look at or work on?
  completed      r1
status:    completed

hello

I'm here and ready. Anything you'd like me to look at or work on?
```

模型的具体回复措辞会有所不同。会话历史已持久化存储在 Nexus 中。如需在浏览器中继续对话，可运行 `bundle exec exe/rho console --open`。对于需要回答追问或人工审批工具调用的交互式任务，请使用浏览器界面。

## 下一步 {#next}

- [终端请求](../use/terminal-requests.md)：查看完整命令行参数、退出码与 Docker 套件调用方式
- [对话、介入与侧边分支](../use/conversations.md)：了解交互式会话操作
- [工具审批与追问表单](../use/approvals-and-questions.md)
