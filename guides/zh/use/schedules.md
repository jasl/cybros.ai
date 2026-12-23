# 定时任务

定时任务（Scheduled job）可将一条执行指令保存在某个会话下，并在稍后的指定时刻单次执行或按周期循环执行。Nexus 负责持久化存储调度计划，并在每次触发时启动一个全新的子会话来运行该指令；执行完毕后，结果会自动汇报回最初的母会话。

## 在浏览器中管理 {#in-the-browser}

在任意会话内部打开 **Scheduled jobs** 面板，或直接点击左侧边栏的 **Scheduled jobs** 全局入口浏览当前工作区下的所有定时任务（按 **Active**、**Paused** 与 **Finished** 分组展示）。你可以创建单次延时/定时任务、指定首次执行时间的固定间隔任务，或绑定 IANA 时区的每日定时任务。管理面板支持编辑参数、立即运行一次（**Run now**）、暂停、恢复、取消以及查看历次触发记录。Telegram 渠道也提供了对应的 `/job` 系列命令。

## 在终端中管理 {#from-the-terminal}

```sh
rho jobs CONVERSATION_ID create once in 30m Check the build and report here
rho jobs CONVERSATION_ID create every 2h Review incoming changes
rho jobs CONVERSATION_ID create daily 09:00 Asia/Shanghai Summarize progress
rho jobs CONVERSATION_ID list
rho jobs CONVERSATION_ID history JOB_ID
rho jobs CONVERSATION_ID pause JOB_ID
rho jobs CONVERSATION_ID resume JOB_ID
rho jobs CONVERSATION_ID cancel JOB_ID
```

若目标会话不在当前默认工作区内，请传入 `--workspace WORKSPACE_ID`；创建任务时可通过 `--model PROVIDER/MODEL` 显式指定执行模型；传入 `--json` 可输出结构化 JSON。使用绝对时间创建单次任务时，时间戳必须带有 `Z` 或显式 UTC 时区偏移量。

## 运行行为与注意事项 {#behavior}

- 每次定时触发都会在一个全新的子会话中独立运行，期间主会话仍可照常对话工作；子会话产出的正式回答会进入主会话的输入队列，在主会话空闲可接收时投递呈现。
- 同一个定时任务同一时刻最多只允许一个未完成的执行实例：若上一次触发的子任务仍在运行，新到点的触发周期会被直接跳过；停机离线期间错过的多次周期恢复后会合并为一次触发，不会扎堆补跑。
- **暂停（Pause）与取消（Cancel）仅影响未来的触发。** 若要终止已经启动正在运行的子任务，请进入对应的子会话执行内部点击停止。
- 单次定时任务状态变为 `completed` 仅代表该次调度已成功派发，其派生的子会话此刻可能仍在运行中；请通过执行历史（Execution history）查看子会话的实际运行状态。
- 通过 rho 创建的定时任务在确定可用工具集时，会捕获创建时刻主会话的 Code mode 与 Subagent 开关选择（或所属 Bot 当前的模式配置）；后续再去修改会话或 Bot 的模式开关不会回写已创建的定时任务。

请确保 Nexus 本体、后台队列 Worker 以及任务所依赖的 Runner、模型供应商或 MCP 服务在触发时刻处于在线可用状态。仅依赖上述服务的定时任务即使在 `rho` 守护进程离线期间也能按时自动执行；但如果任务选用了 Code mode、由 rho 自身提供的工具或应用层生命周期钩子，则触发时仍要求 `rho` 应用进程保持在线。该功能底层的 API 契约详见[定时调度与静默监控](../build/schedules.md)。
