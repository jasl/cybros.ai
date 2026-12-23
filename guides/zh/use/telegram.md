# Telegram 机器人

Telegram 扩展直接运行在 `rho` 守护进程内部，通过长轮询（long polling）主动拉取 Telegram Bot API 更新，无需额外部署 Node.js 服务，也无需暴露公网入站 Webhook 端口——守护进程全程仅发起出站连接。

## 连接 Bot {#connect-a-bot}

在 rho 中，一条 **Connection（连接）** 持有一个物理 Telegram 机器人账号、对应的 Bot Token 及底层长轮询工作线程；而一个 rho **Bot** 则选用某条连接并绑定唯一固定的目标会话（私聊、群组或群组论坛话题 Topic）。只要绑定的目标会话互不重叠，多个 rho Bot 完全可以共用同一条底层 Telegram 连接；而同一个“连接 + 目标会话”组合最多只能归属于一个 Bot。

1. 通过 Telegram 官方的 [BotFather](https://core.telegram.org/bots/features#botfather) 创建一个机器人并妥善保存其 Token。
2. 在 rho 的 **Plugins** 页面启用 **Telegram** 插件。
3. 打开 **Settings → Connections**，点击 **New connection**，填写连接名称并保存 Token（从 Telegram 插件设置页点击管理也会打开同一个连接编辑器）。
4. 打开左侧边栏的 **Bots**，新建一个 Bot 并为其选定一份 Agent 预设（由预设提供模型策略与系统指令）。
5. 在该 Bot 的详情页选定并保存其 **Home Workspace**（主工作区）。
6. 在 **Telegram target** 区域选择刚才创建的共享连接，填入纯数字的 **Chat ID** 与 **Bot owner user ID**（所有者 Telegram 数字用户 ID），按需填入群组话题 **Topic ID**，然后开启目标开关。私聊使用正整数 Chat ID；群组使用负整数 Chat ID；群组内的话题（Topic）则是该群组下的正整数 ID。

Bot 直接复用当前 rho 实例已有的 Nexus 连接。主智能体（Main Agent）专职本地浏览器与 CLI 交互，没有任何隐式的默认 Telegram 绑定。凡是来自未配置目标会话之外的消息一律直接忽略；对于群组 Bot 而言，所有者与机器人的单独私聊窗口也不会自动成为该群组 Bot 的隐藏管理后台。

若偏好在终端向导中配置，可运行 `rho setup telegram`（Docker 套件中运行 `./cybros setup telegram`）：选择或新建一条 Connection 并确认对应的 Telegram 机器人账号，接着选择一个已配置好主工作区的现有 Bot，确认其聊天/话题 ID 与所有者 ID 即可。如果此时守护进程尚未启动，向导会仅保存 Connection 配置；待 `rho` 启动后，执行 `rho setup telegram --finish` 即可直接完成已启用连接的绑定，无需二次重新输入 Token。配置向导本身不会自动探测未知的 Chat ID，不会拉取消息更新，也不会主动向外发送测试消息。

Bot Token 作为只写（write-only）密文私密保存在 rho 的 `settings.json` 中，前端页面与控制 API 仅显示“是否已保存 Token”。编辑时留空输入框会保持原 Token 不变，只有点击显式清除控件才会移除它。系统不设环境变量兜底读取机制，请切勿将 Token 明文写在命令行参数中或提交进版本库。同一个物理 Telegram 机器人账号请确保全局只有一个守护进程实例对其执行轮询，且接入前请先清除该机器人此前可能配置过的外部 Webhook。

关闭某条 Connection 的开关仅停止该条连接自身的轮询；关闭 **Plugins** 页面上的 Telegram 总开关则会停止所有 Telegram 连接；每个 Bot 页面内的目标开关则独立控制单个 Bot 是否接单。

## 用途、访问控制与记忆 {#purpose-access-and-memory}

用途设为 **Personal**（个人自用）的 Bot 仅接收其配置所有者本人发来的私聊消息。用途设为 **External requests**（接待外部请求）的 Bot 则可额外准入在其 **People and groups** 卡片中勾选的人员与群组：群组消息必须同时满足“所在群组已允许”且“发送人未被拒绝/已在允许范围内”才会放行，被拉入忽略名单（ignored）的用户始终不予响应。首次群组准入名单请在浏览器页面中配置；完成初始准入后，配置的所有者可直接在对应的固定 Telegram 目标会话中使用 `/access` 与 `/ignore` 命令动态调整名单（注意：仅仅拥有 Telegram 群管理员头衔并不会自动获得该 rho Bot 的管理权限）。

获准使用同一个群组 Bot 的所有成员共享该 Bot 当前的活跃会话与对话历史，但发言人记忆（Speaker memory）依然严格按“每个人 × 每个 Bot”双重隔离：甲的个人笔记与乙互不混用，同一个人在另一个 Bot 下也是完全独立的另一份笔记。详见[用途定位与记忆边界](sub-agents.md#purpose-and-memory)。

## 当前会话与历史记录 {#current-conversation-and-history}

每个 Bot 在 Telegram 渠道与浏览器控制面之间共享唯一一个当前活跃会话。点击左侧边栏的 Bot 名称即可查看当前对话；点击设置按钮可管理当前会话、历史会话、主工作区及渠道目标。单纯在浏览器中打开浏览 Bot 页面既不会创建会话，也不会产生模型调用。

- 点击 **New conversation** 或在 Telegram 发送 `/new`，会立即在最新的主工作区（Home Workspace）中创建并切换到新会话；该操作不会打断原会话中已受理的运行中工作，如需终止请显式点击 **Stop** 或发送指定任务的 `/stop`。
- 点击 **Resume** 或发送 `/resume ID`，会将指定的历史会话恢复为当前活跃会话，并继续留在它最初所属的原始工作区中（无需额外的恢复步骤）。
- 更换主工作区（Home Workspace）仅影响后续新建的会话；已有会话、恢复的历史会话及定时任务均保持各自原本的工作区不变。清空主工作区会阻止新建会话，但已有工作仍可照常访问。
- 上述影响全局会话切换的操作仅限该 Bot 的所有者执行。群内其他获准成员虽共享对话历史，但针对具体运行中任务的控制操作以及回答挂起的追问，仅限发起该条任务的请求者本人或 Bot 所有者执行。

新建（New）与恢复（Resume）操作会自动归档被替换下来的旧会话（[工作区本身已归档时的例外规则见此](conversations.md#bot-conversations)）。

在浏览器 WebUI 中，除 **Stop** 停止按钮外，Bot 的当前会话与历史会话均为只读视图；即使后来停用或更换了 Telegram 绑定目标，过往对话依然完整保留在该 Bot 的历史列表中，不会混入主智能体的普通会话列表。

Bot 的欢迎语（**Introduction**）可选用默认名称描述、自定义静态文本或直接关闭，展示欢迎语不需要调用模型。

## 消息与斜杠命令 {#messages-and-controls}

在私聊目标中直接发消息即可延续当前对话；在群组中，请 `@` 提及机器人或直接回复（Reply）某条已知的任务状态/机器人回答。发送文件与语音消息同样进入当前会话；追问、工具审批提示与控制按钮也会原路发回已保存的目标路由。同一发送人在**消息合并等待窗口（Message grouping delay）**内连续发出的多条普通文本会自动合并为一次输入提交，而 `/` 斜杠命令则会绕过等待窗口立即生效：

- `/sessions`、`/search` 与 `/history`：查看与检索当前 Bot 已保存的历史会话与当前消息记录。
- `/workspace use ID` 或 `/workspace create NAME`：切换或新建主工作区并立即开启新的当前会话（仅限 Bot 所有者执行）。
- `/job`：管理[定时任务](schedules.md)。切换当前会话后，已创建的定时任务依然绑定在原本的会话与投递路由上。
- `/codemode`：说明 Bot 主会话固定不使用 Code Mode 的策略。Bot 的 **Subagent** 开关默认开启；如需让它在当前主会话内直接同步执行任务，可在 Bot 设置页将其关闭（更改对后续新请求生效，已受理的在途子工作器仍正常跑完并返回结果）。
- `/observe on|off` 与 `/mode assistant|active`：供 Bot 所有者为群组或话题配置后台静默旁听记录（observation）与主动插话参与模式（active participation）。开启旁听会将带发言人归属的群聊消息写入当前会话而不调用模型；主动参与模式则会调用该 Bot 的模型并结合当前会话与发言人记忆上下文决定是否回应，且全程不调用任何外部工具。

发送 `/new` 切换会话后，旧会话迟到的异步结果依然归属并投递回原会话与原目标。如果某条主动参与（active-participation）回复在发出时源会话恰好已被归档，适配器即使在向已归档历史追加记录被拒绝的情况下也会妥善保留投递回执——既不会把回复错贴到新的当前会话里，也不会向群里重复发送第二遍。

## 委托任务与跨 Bot 回复 {#delegated-answers}

Bot 通过已发布的[子智能体角色](sub-agents.md)派生后台子任务；此外，显式的对等消息也可以单独发往另一个符合权限条件的持久化 Bot。当目标接收方 Bot 自身绑定了 Telegram 连接时，其正式结果会优先通过它自己的连接发往一个已知且准入原请求者的目标会话，而绝不会根据前台接待 Bot 的会话去猜测投递目标。若目标会话未准入或不可达，则会明确报告投递不可用；未绑定 Telegram 的 Bot 则走标准的父会话回调汇总路径，由前台接待 Bot 在原对话中代为总结汇报。

跨 Bot 投递在进程重启之间保留唯一的持久化投递回执；遇到状态不明的发送中断时要求走显式恢复流程，而不会盲目自动重发。

## 语音与连接状态 {#voice-and-status}

在每个 Bot 的 **Messages** 卡片下，可从当前账户已启用的 `transcription`（语音转写）与 `speech_generation`（语音合成）模型中分别选定收发语音所用的模型；如果此前保存的模型后来被管理员下架停用，界面仍会保留该选项并标注为当前不可用。

Telegram 扩展运行在 `rho` 进程内部，其关联工具使用内置 Local 环境或显式指定的合格外部 Runner。运行 `rho telegram status`（Docker 套件中运行 `./cybros rho telegram status`）即可查看各条共享连接的运行状态，且绝不会在终端暴露任何明文 Token。
