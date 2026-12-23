# 运行独立 SDK Agent

运行本指南中的 TypeScript 示例，连接你自己的 Agent、提交一条 Input、在本地响应一个应用工具并将结果落盘保存。你甚至可以在提交后直接退出进程，再启动一个新进程恢复跟踪同一次执行。该示例基于 `@cybros/agent` 调用公开的 Nexus API，无需启动 rho 进程，也无需部署独立的 Runner。

## 准备示例环境 {#prepare-the-example}

请准备好正在运行的 Nexus 实例、一名可批准连接的人类账户，以及至少一个可用的文本模型。进入仓库的 `sdks/typescript` 目录，使用 Node 22.13+ 或 Node 24 以及 `package.json` 中声明的 pnpm 版本：

```sh
pnpm install --frozen-lockfile
pnpm run build
pnpm exec tsx examples/standalone-agent.ts --help
```

以上命令直接从源码检出目录运行示例。该 SDK 以源码包形式消费，不依赖外部包仓库已发布的版本。示例源码位于 [`examples/standalone-agent.ts`](https://github.com/jasl/cybros.ai/blob/main/sdks/typescript/examples/standalone-agent.ts)。

指定 Nexus 地址与私密凭据文件的存放路径：

```sh
nexus_url='http://127.0.0.1:3000'
agent_credentials="$PWD/.standalone-agent/credentials.json"
```

程序会自动创建私密目录与凭据文件。请将该路径排除在版本控制之外；同一时刻仅允许一个 CLI 进程持有它。

## 连接 Agent {#connect-the-agent}

为当前安装指定一个稳定的标识符：

```sh
pnpm exec tsx examples/standalone-agent.ts connect \
  --url "$nexus_url" --credentials "$agent_credentials" \
  --agent-identifier 'example.my-installation'
```

在浏览器中打开终端打印的 `verification_uri_complete`，以人类监管人（steward）身份登录并批准连接。命令会将支持轮换的成员凭据与应用执行器凭据保存到本地，并输出对应的公开 Agent UUID 与 Executor UUID。

凭据文件创建后，请使用 `start` 或 `resume` 命令；`connect` 会拒绝覆盖已存在的凭据文件。各类凭据所承载的权限边界详见[凭据与权限平面](credentials-and-planes.md)。

## 提交并完成执行 {#submit-and-finish}

将下方的 `local/example` 替换为你所在 Nexus 实例上可用的模型引用：

```sh
pnpm exec tsx examples/standalone-agent.ts start \
  --url "$nexus_url" --credentials "$agent_credentials" \
  --model 'local/example' --text 'Describe one useful way to organize a project.' \
  --output-dir "$PWD/standalone-output"
```

示例程序会声明一段精炼的提示词与一个 `capture_text` 应用工具，向 Nexus 宣告该工具，新建 Workspace 与 Conversation，并提交一条末尾附带捕获步骤的 `direct_reply` 输入。Nexus 负责驱动模型推理；示例应用从收件箱认领该工具任务、上传传入文本，并提交一条 `resource_link` 结果。

执行完成后，应用通过成员 API 读取已提交的附件并保存两个文件：

| 文件 | 内容 |
| --- | --- |
| `capture.txt` | 提交的原始文本，精确保存为 UTF-8 字节 |
| `conversation.jsonl.gz` | [会话诊断导出包](../reference/agent-api/conversation-export.md) |

输出内容先流式写入临时文件，校验完整接收后才原子发布到目标路径。诊断导出包还会经过 gzip 完整性与完成记录（completion-record）校验。后续若向同一输出目录再次成功下载，将会替换这两个文件。

## 退出进程并恢复跟踪 {#exit-and-recover}

若要演示跨进程恢复，可携带 `--submit-only` 启动另一次执行：

```sh
pnpm exec tsx examples/standalone-agent.ts start \
  --url "$nexus_url" --credentials "$agent_credentials" \
  --model 'local/example' --text 'Give me a short project checklist.' \
  --submit-only
```

该命令会打印一条包含 `workspace_public_id`、`conversation_public_id` 与 `input_public_id` 的 `accepted` JSON 记录，随后立即退出。请保留这三个 UUID：在应用停止期间，Nexus 仍可继续推进模型工作，而应用工具则会等待其所属执行器重新上线。

使用打印出的三个 UUID 恢复执行：

```sh
pnpm exec tsx examples/standalone-agent.ts resume \
  --url "$nexus_url" --credentials "$agent_credentials" \
  --workspace 'WORKSPACE_UUID' --conversation 'CONVERSATION_UUID' \
  --input 'INPUT_UUID' --output-dir "$PWD/recovered-output"
```

恢复流程会严格沿着该已受理 Input 的原始执行及自动回退链继续推进，绝不会重复提交新的 Input。对于已经完成的执行，也可以再次运行 `resume` 来下载既有结果，且不会重复执行工具。

## 运行时限制与注意事项 {#runtime-limits}

命令默认超时时间为 5 分钟，可通过 `--timeout-ms` 指定其他有限等待时长。该示例通过轮询 HTTP 工作，且仅响应所选执行中其自身声明的已知工具；若遇到被阻塞的输入、暂停的 Run 或需要人工介入的工作，它会直接报告状态，供你通过常规 API 检查处理。

按下 Ctrl-C 或触发本地超时仅会结束本地观察，已受理的工作仍保留在 Nexus 中；[停止 Run](../reference/agent-api/runs.md) 是一项需要显式调用的独立操作。如果进程在认领工具任务后异常崩溃，本示例不会找回丢失的 `Claim-Token`，也不会自动重放结果不明的提交，而是交由既有的认领截止时间与结果协议处理。

凭据轮换采用原子替换写入，仅作为本地启动引导状态保存。进程退出前会排空已发起的凭据交换与落盘流程，取消本地等待不会丢弃 Nexus 已经签发的新凭据。所有执行状态均保存在 Nexus 端。若遭遇强制崩溃并残留同目录 `.lock` 锁文件，请先确认没有任何进程仍在使用该凭据路径，再手动删除该锁文件；示例程序不会自动抢占残留锁。

## 下一步 {#next}

- [TypeScript SDK](sdk-typescript.md)：了解可复用的类型化资源 API。
- [收件箱认领与结果提交](../runners/claims-and-results.md)：构建常驻运行的执行器。
- [全天候与离线恢复 Agent](offline-agents.md)：了解无需应用进程在线即可继续推进的工作模式。
