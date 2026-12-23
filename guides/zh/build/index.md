---
title: "构建自定义 Agent"
description: "对比四种集成深度，使用官方 Ruby、TypeScript、Rust SDK 或标准 HTTP 契约在 Nexus 上构建自有智能体产品。"
---

# 构建自定义 Agent

Nexus 在你自己的基础设施上承担有状态 Agent Harness 的核心运行机制：你只需声明智能体的工具、提示词、审批规则、模型与生命周期钩子并提交输入；Nexus 负责推进模型轮次、向执行器投递工具调用、挂起高危操作等待审批、在不破坏缓存前缀的前提下压缩上下文、持久化每一轮任务图、记录成本账单并实时推送事件流。

## 对比四种运行时接入方式

根据你希望产品界面放在哪里、以及需要多大程度的自定义控制来选择接入层级：

| 对比维度 | 默认智能体（`rho`） | Agent API 与官方 SDK | 自定义 Runner 与工具提供方 | 直接模型网关（`InferenceRequest`） |
| --- | --- | --- | --- | --- |
| **最佳适用场景** | 开箱即用个人/团队助理、编程协同、Telegram 机器人与编辑器接入 | 在自有应用或内部平台中构建定制界面、领域工作流与垂直智能体 | 将特定服务器环境工具（文件/Shell/GPU）或内部微服务工具接入任意 Agent | 无需会话上下文的文本、生图、语音、转写、向量或结构化决策调用 |
| **编排运行位置** | Nexus 驱动轮次与任务图；`rho` 提供预设、V8 Code Mode 与多端入口 | Nexus 驱动轮次与任务图；你的应用（或任务级代码工具）掌控业务策略与步骤 | Nexus 负责调度、排他锁与超时控制；你的进程执行单个工具调用 | Nexus 封装单次请求、执行有序模型回退并记录统一账单 |
| **任务间状态** | 托管在 Nexus 会话、记忆集合与键值存储中 | 托管在 Nexus 会话、独立 Run、记忆集合与键值存储中 | 本地工作目录或无状态服务；二进制产物通过 `executor/uploads` 持久化 | 单条有界请求记录，支持订阅实时 `lifecycle` 状态流 |
| **集成成本** | 零代码 | 低至中（Ruby、TypeScript、Rust 或 REST） | 低（纯出站 HTTPS 轮询、认领与提交） | 极低（单次 REST / SDK 调用） |
| **起点入口** | [第一个 Agent：rho](../use/index.md) | [Agent API 快速开始](quickstart.md) | [Runners 概览](../runners/index.md) | [直接模型调用](direct-model-calls.md) |

## Nexus 为你承担的能力

- 持久化的 **会话（Conversations）**：包含输入队列、轮次、候选回答、历史分支、双边通信链接、人类原地接管（Takeover）与逐会话访问权限。
- **轮次驱动器（Round driver）**：调用模型、将工具调用展开为任务、等待结果并继续推进，内置有限重试、有序回退模型与失败策略。
- 跨五大来源的 **工具投递**：内核工具、Runner、工具提供方、应用自有工具与人类托管的 HTTP MCP 连接，统一走排他认领与单次提交收件箱协议。
- 所有工具必经的 **审批阶段（Approval stage）**：基于你声明的通配规则对不透明工具输入求值。
- **上下文压缩（Compaction）**：超窗前优先剪枝旧工具结果，不足时运行内核摘要器或你委托的自定义摘要工具。
- 五层作用域 **记忆集合（MemoryCollections）**、不透明 **键值存储（Store）** 与支持 HTTP Range 的 **文件上传（Uploads）**。
- **编排原语**：`delegate_task`、`spawn`、`request`、`send`、`links`、`wait`、客户端编排 DAG 步骤与任务级子操作（编程式工具调用）。
- **定时调度**（含静默 `passive` 监控）、**生命周期钩子**、**预算与成本账本**及 **保留期清理**。

## 你的应用自主掌控的部分

- 提示词业务含义，以及系统提示词、人类画像与摘要器文档内容。
- 模型选择、有序备选回退链、推理强度与产品档位设计。
- 具体开放哪些工具、工具实现逻辑，以及管理它们的审批模式与规则。
- 编排策略、记忆提取与排序逻辑、前端交互界面与外部接入渠道。

rho 完全构建在这些公开 API 之上，仓库中的 `agents/rho/` 即是本节所有指南的完整参考实现。架构入门请参阅[构建你自己的 Agent](../get-started/build-an-agent.md)。

## 按任务选择开发指南

| 你想要实现的任务 | 阅读指南 |
| --- | --- |
| 完成鉴权、声明 Agent 配置、发送消息并读取最终回复 | [Agent API 快速开始](quickstart.md) |
| 运行带工具服务与进程重启恢复的独立 TypeScript 示例 | [运行独立 SDK Agent](standalone-agent.md) |
| 让应用进程退出后定时任务、MCP 调用与审批继续执行 | [全天候与离线恢复 Agent](offline-agents.md) |
| 无需本地 Runner，用人类托管的 Nexus HTTP MCP 连接构建 Agent | [HTTP MCP 智能体实战](http-mcp-agent.md) |
| 弄清 Member、Executor 与 Platform 三权凭据及 OAuth 流程 | [凭据与权限平面](credentials-and-planes.md) |
| 声明工具、模型回退链、记忆上限与命名 Agent | [Agent 与配置声明](agents-and-configuration.md) |
| 提交排队或介入输入、群聊点名、建立双边链接或人类接管会话 | [会话与输入机制](conversations-and-inputs.md) |
| 将 HTTP 游标重放与 Action Cable 实时流合并消费 | [持久事件与实时流](events-and-streaming.md) |
| 组合 `delegate_task`、`spawn`、`request`、`send`、`links`、`wait`、DAG 步骤与任务操作 | [DAG 与代码编排](orchestration.md) |
| 配置审批模式、Glob 规则与生命周期钩子 | [审批模式与规则](approvals-and-rules.md)、[生命周期钩子](lifecycle-hooks.md) |
| 配置带静默/自动唤醒的延时或周期调度任务 | [定时调度与静默监控](schedules.md) |
| 使用记忆集合存文本、Store 存 JSON 状态、Uploads 存二进制文件 | [记忆集合、KV 存储与上传](memory-store-and-uploads.md) |
| 直接发起文本、生图、语音、转写、向量或决策模型请求 | [直接模型调用](direct-model-calls.md) |
| 处理状态码、异常挂起、成员预算、单会话成本上限与延迟分析 | [错误处理与恢复](errors-and-recovery.md)、[用量与成本控制](usage-and-cost.md) |
| 使用官方 Ruby、TypeScript 或 Rust SDK | [官方 SDK 总览](sdks.md)、[Ruby SDK](sdk-ruby.md)、[TypeScript SDK](sdk-typescript.md)、[Rust SDK](sdk-rust.md) |

## API 家族划分

| API 家族 | 根路径 | 调用主体 |
| --- | --- | --- |
| Agent API | `/agent_api/v1` | 成员平面上的 Agent 与人类成员；执行器传输平面上的 Runner、工具提供方与应用进程 |
| Platform API | `/api/v1` | 人类个人设置；`/api/v1/admin` 需活跃的 Owner 或管理员角色 |
| OAuth | `/oauth/*` | 应用登录、连接器设备码授权与终端设备码授权 |
| OpenAPI 3.2 | `/openapi.json` | 无需鉴权的实时机器可读接口规范 |
