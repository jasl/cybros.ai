# 终端请求

`rho run` 用于在命令行发送单次非交互式请求、打印回复结果并以明确的进程状态码退出。它是 CLI 中唯一的对话执行子命令（CLI 的其余子命令主要负责连接配对、模型选择与插件运维管理）。

在运行请求前，请确保已完成 `rho connect`、保持 `rho server` 守护进程正在运行，并且已选定一个可用模型。你可以通过 `rho models --workload text_generation` 查看当前可用的文本模型标识符，随后在单次请求中通过 `--model provider/model` 传入，或使用 `rho settings '{"default_model":"provider/model"}'` 将其保存为默认模型（请将示例中的 `provider/model` 替换为你自己列表中的实际标识符）。仅仅完成配对连接本身并不会自动替你选定默认模型。完整初始化顺序请参阅[连接宿主机安装的 rho](../get-started/connect-a-host-installation.md)，连接与模型选择常见报错请参阅[故障排查](troubleshooting.md#host-connection-and-first-request)。

```sh
rho run "Summarize the files in this project" --dir /path/on/runner
rho run -p "Summarize the files in this project"
rho run "Explain this image" --attach /path/to/diagram.png
rho run "Check this project" --output-format json --timeout 300
```

| 选项 | 作用说明 |
| --- | --- |
| `--model PROVIDER/MODEL` | 仅在本次请求中覆盖默认模型 |
| `--agent NAME` | 以指定的持久化 Bot 或命名 Agent 身份运行 |
| `--instructions TEXT` | 为本次请求附加自定义指令提示词 |
| `--workspace`、`--runner`、`--dir` | 临时指定本次请求的工作区、Runner 与工作目录，不改动已保存的全局默认值 |
| `-p` | 仅纯净打印最终回答正文（适合管道拼接） |
| `--output-format json` | 输出单个结构化 JSON 结果文档；设为 `stream-json` 则逐行流式输出事件并在末尾输出最终结果 |
| `--attach PATH` | 附加一个守护进程可读的本地文件（可重复多次传入） |
| `--code-mode` / `--no-code-mode` | 覆盖会话当前的 Code mode 开关状态 |
| `--until CMD` / `--attempts N` | 在有界次数内循环尝试，直至验收命令 `CMD` 返回成功或耗尽 `N` 次上限（详见 [Until 验收循环模式](plugins-and-code-mode.md#until-mode)） |
| `--timeout SECONDS` | 超过指定秒数后停止等待 |

默认标准输出会包含本次创建的会话 ID（conversation ID），方便你稍后在浏览器或 CLI 中定位查阅完整历史。

在 TTY 上使用普通文本输出时，支持 [OSC 7501](https://www.superlogical.com/rex/docs/build/program-status) 的终端能够收到命令的状态。开始时为 `working`，结束时为 `done`（完成）、`error`（失败）或 `idle`（取消或中断）。管道、`-p`、JSON 和 stream-JSON 保持原有输出格式。

## 审批与人工决策处理 {#decisions}

非交互式的 `rho run` 无法在终端停下询问你是否批准某个工具：凡是遇到原本需要挂起等待人工审批的工具调用，它都会直接予以拒绝并让模型自行调整后续步骤（已配置的常规放行/拒绝规则依然照常生效，因此绝大多数常规工具调用都能直接运行）。如果模型主动发起需要人类回答的追问，或执行因异常挂起必须由人工拍板，`rho run` 会立即停止其工作并以退出码 `2` 退出。对于需要人工交互决策的任务，请改用浏览器 WebUI、Telegram 或代码编辑器入口。

## 进程退出码 {#exit-codes}

| 退出码 | 含义说明 |
| --- | --- |
| `0` | 当前对话轮次（Turn）正常执行完成 |
| `1` | 执行失败、请求被拒绝、被外部取消，或命令行参数用法错误 |
| `2` | 需要人工介入处理或等待超时；命令会主动停止其发起的工作 |
| `130` | 收到 `SIGINT` 或 `SIGTERM` 中断信号；命令会主动停止其发起的工作 |

需要注意，轮次以退出码 `0` 正常结束，其回复正文里仍有可能是在向你汇报某项客观限制或子任务未达预期——在自动化流水线中将其视为业务成功交付之前，请务必结合回复内容与相关验收检查命令一并核实。

在默认 Docker 套件中，请在安装目录下运行 `./cybros rho run "..." --model provider/model`；注意此时参数中的文件路径均指 `rho` 容器内部的文件系统路径。
