<script setup lang="ts">
import { computed } from 'vue'

const props = withDefaults(defineProps<{ lang?: 'en' | 'zh' }>(), { lang: 'en' })
const isZh = computed(() => props.lang === 'zh')
const prefix = computed(() => (isZh.value ? '/zh' : ''))

const runtimeTracks = computed(() =>
  isZh.value
    ? [
        {
          goal: 'Pro 个人快速部署：在个人服务器、NAS、Mac 或云 VPS 上一键跑起 Nexus + rho',
          effort: '5 分钟（零代码）',
          where: 'Docker 默认套件 / Dokploy / 宿主机安装器',
          href: `${prefix.value}/get-started/install`,
          cta: '安装默认套件',
        },
        {
          goal: '上手第一个 Agent（rho）：对话实时介入、预设、定时任务、Telegram 与编辑器 ACP',
          effort: '日常使用',
          where: 'rho WebUI / Telegram / ACP / CLI',
          href: `${prefix.value}/use/`,
          cta: '进入 rho 专章',
        },
        {
          goal: '团队多用户治理：配置企业 SSO 登录、共享工作区、成员余额与会话预算上限',
          effort: '管理员配置',
          where: 'Nexus 中英双语控制台 & cmctl CLI',
          href: `${prefix.value}/operate/enterprise-sign-in`,
          cta: 'SSO 与团队运维',
        },
        {
          goal: '构建自定义 Agent：使用三语言 SDK 在自有应用中掌控提示词、编排与业务界面',
          effort: 'SDK 集成',
          where: '你的应用进程（Ruby / TypeScript / Rust）+ Nexus',
          href: `${prefix.value}/build/`,
          cta: '构建自定义 Agent',
        },
        {
          goal: '挂载执行环境：把主力开发机、GPU 主机或微服务工具通过纯出站 HTTPS 接入',
          effort: '按需扩展',
          where: '纯出站 Runner & 工作区工具提供方池',
          href: `${prefix.value}/runners/`,
          cta: '部署 Runner',
        },
        {
          goal: '直接调用大模型：通过统一网关发起文本、生图、语音、向量或结构化决策请求',
          effort: '单次 API 调用',
          where: 'InferenceRequest（含实时 lifecycle 订阅）',
          href: `${prefix.value}/build/direct-model-calls`,
          cta: '直接模型调用',
        },
      ]
    : [
        {
          goal: 'Deploy on a personal server, NAS, laptop, or cloud VPS and start using rho',
          effort: '5 min (No code)',
          where: 'Docker stack, Dokploy, or host installer',
          href: '/get-started/install',
          cta: 'Install the Stack',
        },
        {
          goal: 'Onboard to rho: live steering, presets, schedules, Telegram bots, and editor ACP',
          effort: 'Daily usage',
          where: 'rho WebUI, Telegram, Editor ACP, and CLI',
          href: '/use/',
          cta: 'First Agent: rho',
        },
        {
          goal: 'Run for a team: OIDC/OAuth 2.0 SSO, shared workspaces, member balances & caps',
          effort: 'Admin setup',
          where: 'Nexus Console (EN / 中文) & cmctl CLI',
          href: '/operate/enterprise-sign-in',
          cta: 'SSO & Team Ops',
        },
        {
          goal: 'Build custom agents and workflows with your own prompts, tools, and UI',
          effort: 'SDK integration',
          where: 'Your app (TypeScript, Ruby, or Rust) on Nexus',
          href: '/build/',
          cta: 'Build Agents',
        },
        {
          goal: 'Connect workstations, GPU servers, or microservice tools over outbound HTTPS',
          effort: 'Modular',
          where: 'Outbound-only Runners & Tool Provider pools',
          href: '/runners/',
          cta: 'Runners Guide',
        },
        {
          goal: 'Call models directly through the governed multi-provider gateway',
          effort: 'Single API call',
          where: 'InferenceRequest (6 workloads + lifecycle stream)',
          href: '/build/direct-model-calls',
          cta: 'Direct Model Calls',
        },
      ],
)

const chapters = computed(() =>
  isZh.value
    ? [
        {
          step: '第一章 · 开始使用',
          desc: '3 分钟弄清系统结构，5 分钟在个人服务器、NAS、本机或云 VPS 上跑通首个实例。',
          items: [
            { title: 'Cybros 是什么', href: '/zh/overview/what-is-cybros', summary: '了解 Nexus 内核、默认智能体 rho 与纯出站 Runner 如何协同服务个人极客与多用户团队。' },
            { title: '安装默认 Docker 套件', href: '/zh/get-started/install', summary: '一行命令拉起 PostgreSQL、Nexus 与 rho，完成首个管理员创建、应用配对与模型启用。' },
            { title: '交给 Coding Agent 自动安装', href: '/zh/get-started/install-with-an-agent', summary: '将标准安装提示词交给手头的编程智能体，代你完成环境检查、部署与连通性核验。' },
            { title: '发布兼容性与路线图', href: '/zh/overview/roadmap', summary: '查阅滚动发布升级规范（release-and-compatibility）与后续桌面 Runner 演进路线。' },
          ],
        },
        {
          step: '第二章 · 工作原理',
          desc: '循序渐进建立核心心智模型：理解账号、工作区、任务图、三权凭据与安全边界。',
          items: [
            { title: '核心概念', href: '/zh/overview/core-concepts', summary: '掌握 Account、Workspace、Agent、Runner、Conversation、Run、五层记忆集合与信号原语。' },
            { title: '系统架构与出站拓扑', href: '/zh/overview/architecture', summary: '理解为什么 Nexus 是唯一网关、三类执行器角色如何领任务，以及三权凭据平面如何隔离。' },
            { title: '安全与信任模型', href: '/zh/runners/security-model', summary: '厘清受信连接器与不可信外部内容的边界、本机文件访问原则以及内核审批护栏。' },
            { title: '从公有云托管 Agent 迁移', href: '/zh/overview/coming-from-managed-agents', summary: '将 Claude Managed Agents 与 OpenAI Agents API 的概念逐一映射到 Cybros。' },
          ],
        },
        {
          step: '第三章 · 第一个 Agent：rho（独立专章）',
          desc: '全面掌握随 Cybros 开箱交付的参考智能体 rho：日常对话、代码协同、多渠道与自动化。',
          items: [
            { title: '认识 rho 与首次上手导览', href: '/zh/use/', summary: '一站式走通 rho 配对、内置 Nexus 模型面板配置，以及四种交互界面的分工。' },
            { title: '终端与源码首次对话演练', href: '/zh/get-started/first-conversation', summary: '在命令行保存默认模型与标题模型、启动 rho 守护进程并发起第一条请求。' },
            { title: '在宿主机直接安装连接 rho', href: '/zh/get-started/connect-a-host-installation', summary: '在 macOS 或 Linux 主力机原生安装 minimal / full / dev 档位，直接操作本机项目文件。' },
            { title: '对话、实时介入与侧边分支', href: '/zh/use/conversations', summary: '使用 Steer、Queue 与 Send now 引导运行中任务，开启 Side 侧边问答与交互式 WebRTC 终端。' },
            { title: '权限模式、工具审批与追问表单', href: '/zh/use/approvals-and-questions', summary: '切换 Ask / Rules / Bypass 权限，审批挂起命令或站点域名，填写结构化追问表单。' },
            { title: '文件差异审阅、生图与长期记忆', href: '/zh/use/files-images-memory', summary: '审阅 Edited files 快照补丁、在线预览 Markdown/图片、配置生图模型与自动记忆复盘。' },
            { title: '模型回退链、工作区与 Runner 切换', href: '/zh/use/models-workspaces-runners', summary: '在内置 Nexus 面板管理模型、设置有序 Fallback 列表，按会话切换工作区与目标 Runner。' },
            { title: 'Agent 预设（Presets）', href: '/zh/use/agent-presets', summary: '编辑 Personal 与 Peer 预设、配置 MCP 开关、导入导出预设并设置模型跟随模式。' },
            { title: '持久 Bot 与子智能体角色', href: '/zh/use/sub-agents', summary: '管理独立持久身份 Bot 与 worker / planner / explorer / reviewer 子角色委托机制。' },
            { title: '定时任务（Scheduled Jobs）', href: '/zh/use/schedules', summary: '在浏览器或终端创建单次、固定间隔与每日时区定时任务，查看执行历史或立即触发。' },
            { title: '内置插件、Code Mode 与扩展包', href: '/zh/use/plugins-and-code-mode', summary: '启用浏览器、MCP、ACP 等内置插件，用内嵌 V8 Code Mode 编排工具，管理本地扩展包与 Until 循环。' },
            { title: 'Telegram 机器人、编辑器 ACP 与终端调用', href: '/zh/use/telegram', summary: '绑定共享连接与群组 Topic 机器人，在编辑器通过 ACP 接入，或在脚本中使用 rho run。' },
          ],
        },
        {
          step: '第四章 · 构建自定义 Agent（开发者平台）',
          desc: '参考 Claude Managed Agents 与 OpenAI Agents 的分层范式，基于三语言 SDK 构建自有智能体应用。',
          items: [
            { title: '构建概览与四种接入深度对比', href: '/zh/build/', summary: '对比直接使用 rho、使用 Agent API + SDK、自定义 Runner 与直接模型网关的适用边界。' },
            { title: '构建你自己的 Agent 架构指南', href: '/zh/get-started/build-an-agent', summary: '规划连接方式、选定开发语言，并对照 rho 各个子包源码学习标准实现模式。' },
            { title: 'Agent API 快速开始', href: '/zh/build/quickstart', summary: '从获取凭据、发现模型、声明配置到创建工作区与会话，完整跑通第一条程序化回复。' },
            { title: '独立 SDK Agent 与全天候离线恢复', href: '/zh/build/offline-agents', summary: '运行独立 TypeScript 示例，掌握应用进程退出后定时调度、MCP 与审批如何继续推进。' },
            { title: '纯 HTTP MCP 智能体实战', href: '/zh/build/http-mcp-agent', summary: '无需任何本地 Runner，直接复用人类在 Nexus 中托管的 OAuth/Bearer HTTP MCP 连接。' },
            { title: '凭据平面、Agent 配置声明与命名智能体', href: '/zh/build/credentials-and-planes', summary: '深入三权凭据平面、三类 OAuth 流程、长效 API Key、配置冻结与共享传输的命名 Agent。' },
            { title: '会话输入、群聊寻址、双边链接与人类接管', href: '/zh/build/conversations-and-inputs', summary: '使用 @handle 群聊点名、建立 ConversationLink 双边通信以及执行人类原地接管（Takeover）。' },
            { title: '事件流重放与 DAG / 代码编排', href: '/zh/build/orchestration', summary: '合并 HTTP 游标重放与 Action Cable 实时流，组合 delegate_task、spawn、request 与任务级操作。' },
            { title: '审批规则、生命周期钩子与持久化状态', href: '/zh/build/approvals-and-rules', summary: '编写 6 键 Glob 审批规则，挂载 turn_start / stop 钩子，操作记忆集合、KV 存储与 Range 上传。' },
            { title: '直接模型调用、错误恢复与成本分析', href: '/zh/build/direct-model-calls', summary: '调用六大 InferenceRequest 工作负载并订阅生命周期流，处理异常挂起与分析 p50/p95 延迟。' },
            { title: '官方 SDK：Ruby · TypeScript · Rust', href: '/zh/build/sdks', summary: '查阅 cybros_agent、@cybros/agent 与 cybros-agent 的安装、类型约定与观测接口。' },
          ],
        },
        {
          step: '第五章 · Runners 与工具提供方',
          desc: '通过纯出站 HTTPS 将文件、Shell、进程、WebRTC 终端与内部服务工具接入工作区。',
          items: [
            { title: 'Runners 概览与快速上手', href: '/zh/runners/', summary: '区分应用内置 Local Runner、独立主机/容器 Runner 与工作区共享工具提供方池。' },
            { title: '部署 Runner 与交互式 WebRTC 终端', href: '/zh/runners/deploy', summary: '部署宿主机或独立容器 Runner，配置 UDP 端口段或 TURN 中继以启用浏览器实时 PTY 终端。' },
            { title: '工具宣告、收件箱领取与产物捕获', href: '/zh/runners/claims-and-results', summary: '实现 Executor 协议：宣告副作用特征、旋转令牌续期、Action Cable 心跳与 Range 产物绑定。' },
            { title: '工具提供方池与监控排障', href: '/zh/runners/tool-providers', summary: '水平扩展无状态工具池、覆写工作区 nexus.memory 后端，排查执行器离线与超时。' },
          ],
        },
        {
          step: '第六章 · 私有化部署、团队 SSO 与预算运维',
          desc: '面向 Pro 个人自托管（NAS / 家用机 / VPS）与多成员团队（SSO / 预算 / 审计 / 灾备）的完整手册。',
          items: [
            { title: '部署拓扑（NAS / 家用机 / VPS）与 Dokploy', href: '/zh/operate/deployment-layouts', summary: '配置局域网访问、NAS 持久目录、Puma 容量调优，或使用 Dokploy + Traefik 一键启用 HTTPS。' },
            { title: '企业与团队单点登录（SSO）及成员管理', href: '/zh/operate/enterprise-sign-in', summary: '接入 GitLab / OIDC / OAuth 2.0 单点登录，管理成员邀请、角色、离职停用与离线应急恢复。' },
            { title: '模型与供应商配置（云端 / Codex 订阅 / 本地）', href: '/zh/operate/models-and-providers', summary: '配置商业 API Key、Codex OAuth 订阅、OpenRouter 与本地免密端点，复用共享模型定义。' },
            { title: '保留策略、用量统计与会话限额恢复', href: '/zh/operate/retention-usage-budgets', summary: '配置执行明细保留窗口、查阅全局用量统计并恢复触及单会话成本上限的任务。' },
            { title: '工作区权限、数据导出、工作控制台与 cmctl', href: '/zh/operate/work-console', summary: '管理共享/私有工作区与消息策略，导出 JSONL.gz 数据，审阅运行中修正并使用 cmctl 终端运维。' },
            { title: '健康检查、滚动升级与整栈备份恢复', href: '/zh/operate/backup-and-restore', summary: '使用 ./cybros 监控日志、执行带自动快照的滚动升级，以及在异机完整还原备份。' },
          ],
        },
        {
          step: '第七章 · API 与命令行权威参考手册',
          desc: '所有公开 HTTP 路由、状态机枚举、事件字典、26 个内核工具与 CLI 参数的完整中文契约。',
          items: [
            { title: '参考总索引与 OpenAPI 3.2', href: '/zh/reference/', summary: '获取实时同步的 /openapi.json 描述文件，查阅全局状态码、限流策略与核心术语表。' },
            { title: 'Agent API v1 完整契约（38 篇）', href: '/zh/reference/agent-api', summary: '成员与执行器平面的全部资源端点、参数校验、状态码与幂等重放规范。' },
            { title: 'Platform API v1 与 OAuth 契约（19 篇）', href: '/zh/reference/platform-api', summary: '人类个人设置、管理员用户/模型/预算/升级接口，以及三类第一方 OAuth 授权流程。' },
            { title: '内核工具、持久事件与命令行参考', href: '/zh/reference/kernel-tools', summary: '26 个内核工具参数规范、27 种持久事件载荷，以及 rho / ./cybros / cmctl 全量命令速查。' },
          ],
        },
      ]
    : [
        {
          step: 'Chapter 1 · Get Started',
          desc: 'Understand Cybros in 3 minutes and deploy on a personal server, NAS, laptop, or cloud VPS in 5 minutes.',
          items: [
            { title: 'What is Cybros?', href: '/overview/what-is-cybros', summary: 'How the Nexus kernel, the default rho agent, and outbound Runners serve solo self-hosters and teams.' },
            { title: 'Install the Docker Stack', href: '/get-started/install', summary: 'Pull PostgreSQL, Nexus, and rho with one command, create the owner account, pair rho, and add a model.' },
            { title: 'Install with a Coding Agent', href: '/get-started/install-with-an-agent', summary: 'Hand a ready-made prompt to your coding agent to install, pair, and verify Cybros for you.' },
            { title: 'Release Policy & Roadmap', href: '/overview/roadmap', summary: 'Rolling-release upgrade rules, shipped capabilities, and upcoming desktop runner milestones.' },
          ],
        },
        {
          step: 'Chapter 2 · How It Works',
          desc: 'Build a clear mental model progressively: identities, workspaces, durable runs, and security boundaries.',
          items: [
            { title: 'Core Concepts', href: '/overview/core-concepts', summary: 'Learn Account, Workspace, Agent, Runner, Conversation, Run, five-scope MemoryCollections, and signals.' },
            { title: 'Architecture & Outbound Topology', href: '/overview/architecture', summary: 'Why Nexus is the gateway, how the three executor roles claim tasks, and how the three credential planes isolate authority.' },
            { title: 'Security & Trust Model', href: '/runners/security-model', summary: 'Single-account trust domain, trusted connectors vs. untrusted content, local file access, and approval gates.' },
            { title: 'Coming from Managed Agents', href: '/overview/coming-from-managed-agents', summary: 'Map vocabulary from Claude Managed Agents and the OpenAI Agents API to Cybros.' },
          ],
        },
        {
          step: 'Chapter 3 · First Agent: rho (Dedicated Onboarding & Usage)',
          desc: 'Master rho—the reference cowork and personal agent that makes your installation productive on day one.',
          items: [
            { title: 'Meet rho & Onboarding Guide', href: '/use/', summary: 'Start here for rho: pairing, configuring providers in the built-in Nexus panel, and choosing between WebUI, CLI, Telegram, and editors.' },
            { title: 'First CLI & Source Walkthrough', href: '/get-started/first-conversation', summary: 'Configure a default model from the terminal, start the rho daemon, and run your first request.' },
            { title: 'Connect a Host Installation', href: '/get-started/connect-a-host-installation', summary: 'Install rho natively on macOS or Linux (minimal, full, or dev profile) so tools run directly on host files.' },
            { title: 'Conversations, Steering & Side Branches', href: '/use/conversations', summary: 'Steer current work, queue follow-ups, use Send now, open Side branches, and attach interactive WebRTC terminals.' },
            { title: 'Approvals, Questions & Permissions', href: '/use/approvals-and-questions', summary: 'Choose Ask, Rules, or Bypass mode, approve held commands or web sites, and answer structured questions.' },
            { title: 'Files, Images, PDFs & Memory', href: '/use/files-images-memory', summary: 'Inspect Edited files diffs, preview Markdown and images inline, generate images, and manage MemoryCollections.' },
            { title: 'Models, Workspaces & Runners', href: '/use/models-workspaces-runners', summary: 'Manage providers in rho’s Nexus panel, configure fallback chains, and switch workspaces or default runners.' },
            { title: 'Agent Presets, Bots & Subagent Roles', href: '/use/agent-presets', summary: 'Customize Personal and Peer presets, run persistent Bots, and publish worker/planner/explorer/reviewer roles.' },
            { title: 'Scheduled Jobs', href: '/use/schedules', summary: 'Create one-time, interval, or daily scheduled jobs in a conversation or browse workspace-wide schedules.' },
            { title: 'Plugins, Code Mode & Managed Packages', href: '/use/plugins-and-code-mode', summary: 'Enable browser, MCP, or ACP plugins, orchestrate multi-tool JS in Code Mode, and install local extension packages.' },
            { title: 'Telegram Bots, Editor ACP & CLI Requests', href: '/use/telegram', summary: 'Bind Bots to Telegram chats and topics over shared connections, or drive rho from ACP editors and scripts.' },
          ],
        },
        {
          step: 'Chapter 4 · Build Custom Agents (Developer Platform)',
          desc: 'Build your own agent products, workflows, and integrations on Nexus using TypeScript, Ruby, Rust, or HTTP.',
          items: [
            { title: 'Overview & Runtime Options Matrix', href: '/build/', summary: 'Compare rho, the Agent API + SDKs, custom Runners, and direct InferenceRequests side by side.' },
            { title: 'Build Your Own Agent Guide', href: '/get-started/build-an-agent', summary: 'Choose your architecture and language, and map every capability to rho’s reference packages.' },
            { title: 'Agent API Quickstart', href: '/build/quickstart', summary: 'Authenticate, discover a model, declare configuration, create a conversation, and follow an input to completion.' },
            { title: 'Standalone & Always-On Agents', href: '/build/offline-agents', summary: 'Run the standalone TypeScript example and design agents that survive process restarts and quiet schedules.' },
            { title: 'HTTP MCP Agent', href: '/build/http-mcp-agent', summary: 'Build a zero-runner agent using Human-owned Nexus HTTP MCP connections and OAuth.' },
            { title: 'Credentials, Declarations & Named Agents', href: '/build/credentials-and-planes', summary: 'OAuth application login, device flows, API keys, frozen agent configurations, and shared-transport Named Agents.' },
            { title: 'Conversations, Inputs, Links & Takeover', href: '/build/conversations-and-inputs', summary: 'Submit inputs, address group-chat handles, open bilateral ConversationLinks, and perform Human takeover.' },
            { title: 'Events, Streaming & Orchestration', href: '/build/orchestration', summary: 'Follow durable HTTP/Cable feeds and compose delegate_task, spawn, request, authored DAG steps, and task operations.' },
            { title: 'Approvals, Hooks, Memory & Uploads', href: '/build/approvals-and-rules', summary: 'Write glob approval rules, attach turn_start/stop hooks, and use MemoryCollections, Stores, and ranged Uploads.' },
            { title: 'Direct Model Calls & Usage Analytics', href: '/build/direct-model-calls', summary: 'Call all 6 InferenceRequest workloads, subscribe to lifecycle events, and query budgets and latency percentiles.' },
            { title: 'Official SDKs: Ruby · TypeScript · Rust', href: '/build/sdks', summary: 'Install and use cybros_agent (Ruby), @cybros/agent (TypeScript), and cybros-agent (Rust).' },
          ],
        },
        {
          step: 'Chapter 5 · Runners & Tool Providers',
          desc: 'Connect execution environments and shared tool services over outbound-only HTTP.',
          items: [
            { title: 'Runners Overview & Quickstart', href: '/runners/', summary: 'How bundled Local runners, standalone machine runners, and workspace tool providers differ.' },
            { title: 'Deploy a Runner & Interactive Terminal', href: '/runners/deploy', summary: 'Deploy container or host runners and configure UDP or TURN for interactive WebRTC terminals.' },
            { title: 'Tools, Claims, Deadlines & Captures', href: '/runners/claims-and-results', summary: 'Announce effect profiles, claim inbox tasks, answer Cable pings, extend deadlines, and upload resource_link captures.' },
            { title: 'Tool Providers & Troubleshooting', href: '/runners/tool-providers', summary: 'Serve workspace-pooled tools, override nexus.memory, and diagnose offline or expired claims.' },
          ],
        },
        {
          step: 'Chapter 6 · Self-Host, Team SSO & Operate',
          desc: 'Deploy on a home server, NAS, or VPS, and administer SSO, multi-user budgets, workspaces, and backups.',
          items: [
            { title: 'Deployment Layouts (NAS / Home / VPS) & Dokploy', href: '/operate/deployment-layouts', summary: 'LAN, NAS volume, split-host topologies, capacity sizing, and Dokploy + Traefik + Cloudflare HTTPS setup.' },
            { title: 'Enterprise & Team SSO + User Management', href: '/operate/enterprise-sign-in', summary: 'Configure OIDC/OAuth 2.0 SSO (GitLab, Google, Entra ID, Okta, Keycloak), invitations, roles, and recovery.' },
            { title: 'Models, Providers & Shared Definitions', href: '/operate/models-and-providers', summary: 'Configure cloud API keys, Codex OAuth subscriptions, OpenRouter, local GPUs, and inherited model definitions.' },
            { title: 'Retention, Usage & Cost Recovery', href: '/operate/retention-usage-budgets', summary: 'Configure execution-detail retention, inspect usage statistics, and recover cost-capped runs.' },
            { title: 'Workspaces, Exports, Work Console & cmctl', href: '/operate/work-console', summary: 'Manage workspace ACLs and messaging, export JSONL.gz archives, inspect runs, and administer via cmctl.' },
            { title: 'Status, Upgrades, Backup & Restore', href: '/operate/backup-and-restore', summary: 'Monitor services, apply rolling updates safely, and verify full installation backups and restores.' },
          ],
        },
        {
          step: 'Chapter 7 · Normative Reference',
          desc: 'Complete wire contracts, OpenAPI 3.2 specification, status tables, kernel tools, and CLI flags.',
          items: [
            { title: 'Reference Index & OpenAPI 3.2', href: '/reference/', summary: 'Fetch /openapi.json and look up global event types, statuses, rate limits, and glossary definitions.' },
            { title: 'Agent API v1', href: '/reference/agent-api', summary: 'Every Member and Executor endpoint, parameter envelope, status code, and replay rule.' },
            { title: 'Platform API v1 & OAuth', href: '/reference/platform-api', summary: 'Human personal settings, administrator endpoints, and the three first-party OAuth ceremonies.' },
            { title: 'Kernel Tools & CLI Reference', href: '/reference/kernel-tools', summary: 'All 26 kernel tools and complete command-line flags for rho, ./cybros, and cmctl.' },
          ],
        },
      ],
)
</script>

<template>
  <div class="cy-docshub">
    <!-- Header -->
    <div style="margin-bottom: 30px;">
      <span class="cy-eyebrow">
        <span class="cy-eyebrow-dot" />
        {{ isZh ? 'CYBROS 中文使用与开发文档' : 'Cybros Documentation' }}
      </span>
      <h1 style="font-size: clamp(1.75rem, 3.6vw, 2.25rem); font-weight: 800; letter-spacing: -0.03em; margin: 14px 0 10px; line-height: 1.18;">
        {{ isZh ? '循序渐进掌握 Cybros、rho 与 Nexus' : 'Learn Cybros Step by Step' }}
      </h1>
      <p style="font-size: 15.5px; line-height: 1.68; color: var(--cy-ink-secondary); margin: 0;">
        {{
          isZh
            ? '全站提供完整的简体中文与英文双语版本。无论你想在个人服务器 / NAS / 云 VPS 上跑通第一个智能体 rho，为多成员团队配置 SSO 与预算管理，还是基于三语言 SDK 开发自定义 Agent，都可以从下方按顺序深入。了解定位与对比可前往 '
            : 'Available in both English and Simplified Chinese. Start with a 5-minute install on your server or NAS, configure team SSO and budgets, or build custom agents with our SDKs. For positioning and comparisons, see '
        }}
        <a :href="`${prefix}/use-cases`">{{ isZh ? '应用场景' : 'Use Cases' }}</a>
        {{ isZh ? ' 与 ' : ' and ' }}
        <a :href="`${prefix}/compare`">{{ isZh ? '方案对比' : 'Compare' }}</a>.
      </p>
    </div>

    <!-- Choose Your Starting Point Matrix -->
    <h2 style="font-size: 1.28rem; font-weight: 750; margin: 0 0 14px; border: none; padding: 0;">
      {{ isZh ? '选择你的起点' : 'Choose Your Starting Point' }}
    </h2>
    <div class="cy-tracks-wrap" style="margin-bottom: 40px;">
      <table class="cy-tracks-table">
        <thead>
          <tr>
            <th>{{ isZh ? '你的目标' : 'You want to' }}</th>
            <th>{{ isZh ? '投入成本' : 'Effort' }}</th>
            <th>{{ isZh ? '运行载体' : 'Where it runs' }}</th>
            <th>{{ isZh ? '入口' : 'Start here' }}</th>
          </tr>
        </thead>
        <tbody>
          <tr v-for="(row, idx) in runtimeTracks" :key="idx">
            <td><strong>{{ row.goal }}</strong></td>
            <td><span class="cy-badge">{{ row.effort }}</span></td>
            <td style="color: var(--cy-ink-secondary);">{{ row.where }}</td>
            <td style="white-space: nowrap;">
              <a :href="row.href" style="font-weight: 700; text-decoration: none;">{{ row.cta }} →</a>
            </td>
          </tr>
        </tbody>
      </table>
    </div>

    <!-- Progressive Chapters -->
    <div style="display: flex; flex-direction: column; gap: 34px;">
      <section v-for="(ch, cIdx) in chapters" :key="cIdx" class="cy-chapter-block">
        <div class="cy-chapter-head">
          <h2 style="font-size: 1.25rem; font-weight: 760; margin: 0 0 4px; border: none; padding: 0;">
            {{ ch.step }}
          </h2>
          <p style="margin: 0; font-size: 14px; color: var(--cy-ink-secondary);">
            {{ ch.desc }}
          </p>
        </div>

        <div class="cy-chapter-grid">
          <a v-for="(item, iIdx) in ch.items" :key="iIdx" :href="item.href" class="cy-doc-item">
            <div class="cy-doc-item-title">{{ item.title }}</div>
            <div class="cy-doc-item-desc">{{ item.summary }}</div>
          </a>
        </div>
      </section>
    </div>
  </div>
</template>

<style scoped>
.cy-docshub {
  padding: 8px 0 32px;
  min-width: 0;
  max-width: 100%;
}

.cy-tracks-wrap {
  width: 100%;
  max-width: 100%;
  overflow-x: auto;
  -webkit-overflow-scrolling: touch;
  border: 1px solid var(--cy-border);
  border-radius: 10px;
  background: var(--cy-bg-elevated);
}

.cy-tracks-table {
  width: 100%;
  min-width: 580px;
  border-collapse: collapse;
  display: table !important;
  margin: 0 !important;
  font-size: 13.5px;
}

.cy-tracks-table th,
.cy-tracks-table td {
  padding: 12px 14px;
  border: none !important;
  border-bottom: 1px solid var(--cy-border) !important;
  text-align: left;
  vertical-align: middle;
  line-height: 1.5;
}

.cy-tracks-table tr:last-child td {
  border-bottom: none !important;
}

.cy-chapter-head {
  margin-bottom: 14px;
  padding-bottom: 10px;
  border-bottom: 1px solid var(--cy-border);
}

.cy-chapter-grid {
  display: grid;
  grid-template-columns: repeat(2, minmax(0, 1fr));
  gap: 12px;
}

.cy-chapter-grid > * {
  min-width: 0;
}

@media (max-width: 720px) {
  .cy-chapter-grid {
    grid-template-columns: minmax(0, 1fr);
  }
}

.cy-doc-item {
  display: block;
  padding: 14px 16px;
  border-radius: 9px;
  border: 1px solid var(--cy-border);
  background: var(--cy-bg-elevated);
  text-decoration: none !important;
  min-width: 0;
  overflow-wrap: break-word;
  transition: border-color 0.15s ease, transform 0.15s ease;
}

.cy-doc-item:hover {
  border-color: var(--cy-emerald);
  transform: translateY(-1px);
}

.cy-doc-item-title {
  font-size: 14.5px;
  font-weight: 700;
  color: var(--cy-ink);
  margin-bottom: 5px;
}

.cy-doc-item:hover .cy-doc-item-title {
  color: var(--cy-emerald);
}

.cy-doc-item-desc {
  font-size: 13px;
  line-height: 1.55;
  color: var(--cy-ink-secondary);
}
</style>
