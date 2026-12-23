---
title: "第一个 Agent：rho"
description: "全面上手随 Cybros 默认交付的个人与工程协同智能体 rho：浏览器 WebUI、CLI、Telegram 多机器人与编辑器 ACP。"
---

# 第一个 Agent：rho

**rho** 是随 Cybros 默认交付的成品智能体，也是绝大多数用户安装后日常使用的第一个 Agent。它将「7×24 在线的个人与团队助理」与「对标 Claude Code / Codex / OpenCode 标准的全栈编程智能体」合二为一。

rho 完全构建在 Nexus 公开的 API 契约之上，没有任何内核私有特权：它作为普通 Agent 成员通过 OAuth 或 API Key 完成配对，通过 Agent API 声明工具与审批规则，并在同一个应用连接上提供本机 Local Runner 服务。这也使 `agents/rho/` 成为你开发自定义智能体的完整参考实现。

## 四种交互界面，共享同一套状态

同一个运行中的 `rho` 守护进程同时支撑以下四种入口，配置统一保存在 `<RHO_HOME>/settings.json`，会话记录统一持久化在 Nexus 中：

| 入口 | 适用场景 | 详细指南 |
| --- | --- | --- |
| **浏览器 WebUI** | 日常多轮对话、运行中实时介入（Steer / Send now）、审批工具调用、审阅代码改动快照、管理预设/Bot/定时任务以及通过内置 **Nexus** 面板管理模型 | [对话、介入与侧边分支](conversations.md) |
| **终端 CLI (`rho`)** | 单次或附着式 `rho run` 命令、`--until` 测试验收循环、脚本化批处理与进程日志查看 | [首次 CLI 对话演练](../get-started/first-conversation.md)、[终端请求](terminal-requests.md) |
| **Telegram 机器人** | 在手机私聊或群组 Topic 中绑定独立 Bot 身份，共享连接池并按发言人隔离记忆 | [Telegram 机器人](telegram.md) |
| **代码编辑器 (ACP)** | 通过 `rho-acp` 在 Zed 等支持 Agent Client Protocol 的编辑器中直接驱动会话与读写缓冲区 | [代码编辑器（ACP）](editors-acp.md) |

## 新手四步上手清单

如果你尚未部署 Cybros，请先完成[安装默认套件](../get-started/install.md)（若已有运行中的 Nexus，也可参阅[连接宿主机安装的 rho](../get-started/connect-a-host-installation.md)）。随后在浏览器中按以下四步走通：

1. **完成连接配对**：打开 rho 页面并点击 **Connect to Nexus**。全新 Nexus 实例会引导你创建首个管理员（Owner）账号，批准后即同时连好 rho 的 Agent 身份与内置 Local Runner。
2. **在内置 Nexus 面板启用模型**：当尚无可用文本模型时，点击首页提示横幅中的 **Open Nexus model settings**（或进入 **Settings › Nexus**），配置商业 API Key、Codex OAuth 订阅、OpenRouter 或本地推理端点，并打开目标模型的可见开关。
3. **确认默认模型**：若启用了多个文本模型，在 **Settings › Defaults** 中选定默认模型（**Default model**）及可选的有序备选列表（**Fallback models**）。
4. **发起第一次协同**：在左侧边栏新建对话，保持输入框下方权限芯片为 **Ask before changes**（修改前询问），让 rho 查看当前工作目录（Docker 套件默认为 `/home/runner`，宿主机安装默认为 `~/.rho/work`）中的文件。

## 预设、主智能体、Bot 与子角色

rho 将「可复用配置」与「持久对话身份」清晰分离：

- **Agent Presets（预设）**：位于 **Settings › Agent Presets**，保存提示词、模型策略、工具选择、MCP 排除项与审批规则。默认预置面向个人主智能体的 **Personal** 与面向受限分身/群机器人的 **Peer**。
- **Main Agent（主智能体）**：负责 **Personal Desk** 常驻主场与独立任务线程，默认采用 `mode: "index"` 目录记忆跨会话共享，支持按会话独立开关 **Code mode** 与 **Subagent**。
- **Scoped Peers / Bots（受限分身与机器人）**：收拢于左侧底部 **Channels & Peers › Scoped Peers**，每个 Bot 绑定具体的 Telegram 群组或 Topic，拥有独立的主工作区与历史记录。
- **Subagent roles（子智能体角色）**：位于 **Settings › Subagent roles**，预置 `worker`、`planner`、`explorer` 与 `reviewer` 四类委托角色供主智能体与 Bot 派生子任务。

## 循序渐进指南路径

| 任务目标 | 对应指南 |
| --- | --- |
| 开始对话、运行中实时介入（Steer）、开启 Side 侧边分支并审阅文件快照 | [对话、介入与侧边分支](conversations.md) |
| 切换 Ask / Rules / Bypass 权限模式并处理挂起的审批或结构化追问 | [工具审批与追问表单](approvals-and-questions.md) |
| 在线预览或下载文件、图片与 PDF，管理记忆集合与后台自动记忆复盘 | [文件、图片与长期记忆](files-images-memory.md) |
| 在内置 Nexus 面板配置模型与回退链，切换工作区与默认 Runner | [模型、工作区与执行器](models-workspaces-runners.md) |
| 编辑与导入导出预设，配置子角色模型跟随（`Follow the delegator`） | [Agent 预设（Presets）](agent-presets.md) |
| 管理持久 Bot 身份、外部访客隔离边界与子智能体角色 | [Bot 与子智能体角色](sub-agents.md) |
| 配置单次、间隔或每日时区定时任务（Scheduled jobs） | [定时任务](schedules.md) |
| 启用浏览器、MCP、ACP 等插件，使用 V8 Code Mode 与本地受管扩展包 | [插件、Code Mode 与扩展包](plugins-and-code-mode.md) |
| 连接 Telegram 机器人、ACP 编辑器与命令行请求 | [Telegram 机器人](telegram.md)、[代码编辑器（ACP）](editors-acp.md)、[终端请求](terminal-requests.md) |
| 诊断连接、设置格式或模型选择异常 | [故障排查](troubleshooting.md) |
