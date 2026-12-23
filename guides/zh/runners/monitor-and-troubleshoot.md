# 监控与故障排查

## 检查 Runner 是否已连接 {#is-the-runner-connected}

```sh
rho status                           # 在 Runner 所在机器上执行
./cybros rho status                  # 在组合 Docker 套件目录中执行
docker exec <rho-container> rho status  # 在独立 rho 容器中执行
rho runners                          # 在 Agent 所在环境查看当前可用的 Runner 列表
```

在 Nexus 浏览器控制台中，**Runners** 页面会列出你名下管理的每一台 Runner 及其在线状态（存在活跃收件箱实时订阅时显示 `online`，断开后显示 `offline` 与 `last_seen_at`，从未连接显示 `not_yet_seen`）和凭据状态。在线状态仅供界面展示参考；Nexus 始终按准入资格（而非在线状态）投递任务，因此离线的 Runner 只会暂存投递给它的收件箱任务，待其重连后继续处理，或由任务截止时间超时结算。

`last_seen_at` 仅代表“当前凭据纪元下的地址最近一次通信时间”——不代表健康状态，不代表环境就绪，也不保证后续任务一定执行成功。

## 任务未执行时的排查清单 {#nothing-is-executing}

| 检查项 | 排查方法 |
| --- | --- |
| 是否已选定目标 Runner？ | 检查会话绑定的默认 Runner，或运行 `rho runners use`。缺少目标的调用会以 `runner_target_required` 失败；发往无权使用 Runner 的调用会直接报错，而不会自动漂移到其他 Runner。 |
| 调用是否正挂起等待人工审批？ | 查看会话界面是否有待批准卡片；Runner 只会收到已获批准的调用。 |
| Runner 是否已宣告该工具？ | 请求 `GET /agent_api/v1/executors/{id}` 检查 `services.runner.tools`。无人提供服务的工具名会以 `tool_not_served` 失败。 |
| 传输凭据是否仍然有效？ | 运行 `rho status`；若凭据被吊销、过期或被新配对顶替，执行 `rho connect` 重新连接。服务端返回 `401` 时不会附带任何细节原因。 |
| 当前 Agent 是否有权使用该 Runner？ | 检查独立 Runner 的[分配范围](deploy.md#identity-and-scope)，或确认内置 Local 环境是否归属当前应用实例。 |

哪怕同一位人类成员同时管理两个 `rho` 实例，另一个实例内置的 Local Runner 也不会出现在当前实例的 `rho runners` 列表中——Local 能力严格绑定应用所有权。如果多个实例需要共用同一个执行环境，请部署并接入独立 Runner。此外，Nexus **Runners** 页面展示的是当前人类成员名下管理的所有注册地址，范围通常大于某一个具体 Agent 有权调用的 Runner 列表。

## 任务超时处理 {#a-task-expired}

已被认领但超过截止时间仍未提交结果的调用，会由清扫器按任务冻结的副作用画像结算：可重放调用以 `tool_timeout` 失败并可自动重试；不可重放调用由于外部副作用可能已经发生，会进入 `uncertain` 状态并等待人工下达 `retry` 或 `abandon` 决策。耗时较长的工具应主动续期自身的截止时间；如果无法及时续期，Runner 最好先提交部分结果，而不是静默失联。

## 优雅停机 {#stop-cleanly}

请为容器配置 30 秒停止宽限期。`rho` 收到终止信号后会清理其派生的子进程组，并让已认领的任务完成提交或按自身截止时间自然过期。无论 Runner 本地如何表现，Nexus 的认领令牌隔离、超时结算与结果完整性校验始终是最终权威。

## 日志与诊断工具 {#logs-and-diagnostics}

- 容器环境运行 `docker logs <rho-container>`，宿主机部署查看系统服务管理器日志。
- 运行 `rho doctor --strict` 检查本地运行时与外部工具依赖（如 Playwright、文档处理工具），全程不会发起模型请求。
- 在组合 Docker 套件中运行 `./cybros logs rho` 查看内置 Runner 日志。

对外分享日志前，请务必删去凭据令牌、私密配对链接、敏感提示词及工作文件内容。

## 管理执行器地址 {#manage-an-address}

点击某个 Runner 的名称即可查看其已保存的工具列表、技能文档、环境信息以及关联的可读 Run 列表。能力列表为空仅表示当前保存的宣告事实为空，并不证明该程序从未连接宣告过。关联的 Run 列表基于保留的任务目标记录或当前活跃认领者筛选；已被回收清理的执行明细以及尚未被认领的工具提供方池化任务不会建立关联。页面上的统计数字反映的是 Run 状态分布，而非机器当前的实时负载。

- **Revoke credentials（吊销凭据）**：立即废止当前所有凭据的认证效力，但保留该执行器地址本身。后续可让程序重新配对，或重新签发一把应用执行器静态密钥。
- **Revoke runner（永久吊销 Runner）**：永久终结该执行器地址；之后再次连接将创建一个全新的地址与 UUID。

两项操作完成后都会回到原详情页，方便你核对变更后的状态。单独吊销某把静态应用密钥不会影响其他密钥。只有当前的人类管理者本人才能管理该 Runner（包括范围为 `account_wide` 的共享 Runner）。

吊销操作并不代表远程机器上的子进程已经停止或本地文件已被回滚；已经开始运行的任务仍沿用既有的截止时间与副作用结算规则。为新工作切换默认 Runner 请在应用界面或 SDK 中操作——Nexus 控制台不会中途切换运行中会话的 Runner，不会迁移机器文件，也不负责远程程序的版本升级。
