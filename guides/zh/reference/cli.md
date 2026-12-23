# 命令行参考

系统提供三个命令行工具，各自维护独立的配置主目录与凭据存储。运行 `COMMAND help` 与 `COMMAND help SUBCOMMAND` 可查看当前配置下可用的完整选项。

## `rho` {#rho}

默认智能体 rho 的控制面 CLI。在默认 Docker 套件中，请在安装目录下以 `./cybros rho …` 方式运行。

`--nexus-url URL` 用于指定连接的 Nexus 地址；后续命令默认沿用保存在 `RHO_HOME` 中的地址，每个主目录唯一绑定一个 Nexus 实例。对于 HTTP URL，`localhost` 与 `127.0.0.1` 等价，rho 统一通过 `127.0.0.1` 建立连接，但协议方案（scheme）、端口与路径仍须严格一致；HTTPS 则保留原始主机名用于证书校验。

| 命令 | 用途 |
| --- | --- |
| `rho server [--bind] [--port] [--display-name] [--work-dir] [--workspace] [--expect-external-encryption] [--unsafe-plaintext]` | 在前台启动 rho 守护进程 |
| `rho setup [--nexus-url URL]`, `rho setup model`, `rho setup telegram [--finish]` | 运行交互式终端初始化向导，或单独执行其中某一环节 |
| `rho connect [--api-key\|--api-key-stdin]`, `rho disconnect`, `rho status` | 通过 OAuth 或 API Key 连接/断开 Nexus，以及查看连接状态 |
| `rho console [--open]` | 打印或在浏览器中打开 WebUI 的公开访问地址 |
| `rho run "…" [--model] [--agent] [--instructions] [--workspace] [--runner] [--dir] [--attach] [-p] [--output-format text\|json\|stream-json] [--until CMD] [--attempts N] [--timeout] [--[no-]code-mode]` | 发起单次非交互式终端请求；详见[终端请求（rho run）](../use/terminal-requests.md) |
| `rho models [--workload …]` | 列出 Nexus 中当前可用的模型 |
| `rho workspaces`, `rho workspaces create NAME`, `rho workspaces use ID` | 查看、创建工作区并设置本地默认工作区 |
| `rho runners`, `rho runners use ID\|--none`, `rho set_default_runner CONVERSATION_ID RUNNER_ID` | 查看可用 Runner、设置全局默认 Runner 或修改指定会话的默认 Runner |
| `rho persona show\|set FILE\|reset` | 读取、更新或重置当前人类用户的 Persona 画像文档 |
| `rho memory CONVERSATION ls\|read\|grep\|write\|edit\|delete [--speaker SPEAKER_UUID]` | 管理[记忆文档](../use/files-images-memory.md#memory) |
| `rho memory-review CONVERSATION [status\|enable\|disable\|resume]` | 管理可选的[后台记忆审阅整理](../use/files-images-memory.md#background-memory-review) |
| `rho jobs CONVERSATION create\|list\|history\|pause\|resume\|cancel` | 管理会话定时任务（Schedules） |
| `rho agents [duplicate SOURCE NAME [owner\|external]\|rm NAME]` | 列出、复制或移除持久化 Bot 身份 |
| `rho bots current\|new\|resume\|history …` | 查看或切换某个 Bot 的当前活跃会话 |
| `rho presets [import\|import-file\|export\|duplicate\|rm …]` | 导入、导出、复制或删除 [Agent 预设（Presets）](../use/agent-presets.md) |
| `rho extensions list\|enable\|disable\|configure\|packages` | 管理插件开关、插件配置与受管本地扩展包 |
| `rho settings [JSON]` | 读取或局部更新核心设置 |
| `rho mcp [probe\|enable\|disable\|login\|logout NAME]` | 管理本地 MCP 服务器连接与登录 |
| `rho web fetch URL [--raw]` | 预览 `web_fetch` 工具抓取指定 URL 的实际读取结果 |
| `rho telegram status` | 查看共享 Telegram 连接、运行状态与消息偏移量（offset） |
| `rho acp-agents [probe\|enable\|disable NAME\|sessions\|kill\|logs SESSION]` | 管理委托调用的 ACP 子智能体 |
| `rho processes`（`rho ps`）, `rho logs ID [--tail N]`, `rho kill ID` | 查看 Runner 上的后台进程、读取日志或终止进程 |
| `rho env [DIR]`, `rho runner` | 查看或修改本地工作目录与内置 Runner 身份信息 |
| `rho version`, `rho doctor [--strict]`, `rho update [--dry-run\|--rollback\|--restart]`, `rho uninstall [--purge] [--force]` | 查看版本、环境自检、升级与卸载安装 |
| `rho-acp [--mode] [--model] [--runner]`, `rho-acp connect` | 启动面向代码编辑器的 ACP 标准输入输出服务端 |

`rho settings` 会打印当前核心配置；传入带引号的 JSON 对象即可仅更新指定字段。例如，先查看可用模型，保存默认对话模型与会话标题生成模型，再回读确认：

```sh
rho models
rho settings '{"default_model":"kimi_code/k3.1-pro","conversation_title_model":"deepseek/deepseek-flash"}'
rho settings
```

请替换为本机 `rho models` 实际输出的模型引用名。上例将 Kimi 设为默认对话模型、DeepSeek Flash 设为自动标题生成模型，其余设置保持不变。配置写入 `<RHO_HOME>/settings.json`，且在 rho 运行期间立即生效。

除 `run` 以外的交互调试动词（如 `do`、`say`、`watch`、`approve` 等）归属于开发专用 gem `rho-dev`，正式发行包不包含这些命令。

在安装了 `rho-dev` 的开发环境中，可使用以下命令查看与修复[会话成本上限](agent-api/conversations.md#cost-limits)：

| 命令 | 用途 |
| --- | --- |
| `rho conversation cost ID` | 读取会话成本上限与当前累计消耗 |
| `rho conversation cost ID AMOUNT` | 按账户计费单位设置成本上限 |
| `rho conversation cost ID off` | 清除成本上限 |
| `rho retry RUN_ID [TASK_KEY]` | 调整上限后重试因成本触顶被拒绝的 Task |

仅修改成本上限不会自动重启已停止的工作：`resume` 仅适用于被显式暂停（paused）的 Run；成本上限拒绝需使用任务级 `retry`，以保留已完成的工具步骤。

`rho connect --api-key` 会在无回显提示下交互读取密钥；在自动化脚本中，`--api-key-stdin` 从标准输入读取单个 JSON 对象：`access_token` 对应 Agent 成员平面密钥，`executor_access_token` 对应其应用传输平面密钥。连接完整应用时两枚密钥均必填，且两个命令行参数互斥。密钥经远端核验后会存入与 OAuth 相同的私密凭据库中，不启用刷新轮换调度。详见[连接宿主机安装的 rho](../get-started/connect-a-host-installation.md)。

`rho setup telegram` 用于配置共享连接，并在守护进程运行时将已有 Bot 绑定到明确的聊天/话题与所有者；传入 `--finish` 可直接绑定已保存且启用的连接而无需重新输入令牌。详见 [Telegram 机器人](../use/telegram.md)。

`rho-dev` 还提供 `rho skills` 用于列出 Agent 级、工作区级与本地项目级技能。`rho skills push DIR`、`rho skills show NAME` 与 `rho skills rm NAME` 默认操作当前 rho Agent 的 `agent/skills/` 作用域；附加 `--scope workspace` 可管理工作区共享技能。

## `./cybros` {#cybros}

默认 Docker 套件位于安装目录下的综合管理脚本。

| 命令 | 用途 |
| --- | --- |
| `init`, `install`, `instructions` | 初始化配置、拉取镜像并打印浏览器初始化指引地址 |
| `status`, `logs [nexus\|rho]`, `manager logs` | 检查健康状态与查看各服务日志 |
| `up`, `stop` | 启动与停止套件服务（保留持久化数据） |
| `setup`, `setup model`, `setup telegram` | 运行交互式终端初始化向导 |
| `connect` | 重新配对连接 rho |
| `rho …`, `cmctl …` | 调用容器内置的 `rho` 与 `cmctl` 管理命令 |
| `check`, `update [RELEASE] [--no-backup]`, `upgrade-status`, `upgrade-log`, `upgrade-resume ID`, `update-manager` | 检查更新与执行升级；详见[状态监控、日志与升级](../operate/status-logs-upgrades.md) |
| `backup`, `backups`, `restore BACKUP_ID DIRECTORY` | 创建、列出与恢复数据快照；详见[备份与恢复](../operate/backup-and-restore.md) |
| `compose …`, `manager …` | 透传标准 Docker Compose 命令供运维修复使用 |

安装脚本选项：`--dir`、`--yes`、`--no-start`、`--upgrade-manager`、`--help`。

## `cmctl` {#cmctl}

基于 Platform API 的人类运维命令行工具；详见 [cmctl 运维命令行](../operate/cmctl.md)。

| 命令 | 用途 |
| --- | --- |
| `cmctl login --url URL [--device \| --email EMAIL [--password-stdin]]`, `cmctl logout [--local]`, `cmctl status` | 管理本地保存的运维登录会话 |
| `cmctl setup --url URL [--device]` | 交互式供应商与模型初始化向导 |
| `cmctl providers`, `cmctl provider add\|edit\|show\|enable\|disable\|discover\|reset ID`, `cmctl provider key set\|clear ID` | 管理供应商连接与 API 密钥 |
| `cmctl models [--available] [--workload …]`, `cmctl model add\|edit\|hide\|unhide\|test\|invalidate\|restore\|remove\|reset REF` | 管理模型定义、可见性、测试与覆盖重置 |
| `cmctl account cost-unit UNIT`, `cmctl account retention [DAYS\|off]` | 管理账户计费单位与执行明细保留期 |

通过 `CMCTL_HOME` 环境变量或 `--home DIR` 选择连接目录；每个目录保存一个登录会话。
