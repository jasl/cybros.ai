<script setup lang="ts">
import { computed, ref } from 'vue'
import MarketingShell from './MarketingShell.vue'

const props = withDefaults(
  defineProps<{
    lang?: 'en' | 'zh'
  }>(),
  {
    lang: 'en',
  },
)

const isZh = computed(() => props.lang === 'zh')
const prefix = computed(() => (isZh.value ? '/zh' : ''))

const installCmd = 'curl -fsSL https://raw.githubusercontent.com/jasl/cybros.ai/main/install/stack/install.sh | sh'
const copied = ref(false)
async function copyInstall() {
  try {
    await navigator.clipboard.writeText(installCmd)
    copied.value = true
    setTimeout(() => {
      copied.value = false
    }, 2000)
  } catch {
    copied.value = false
  }
}

const activeScenario = ref(0)
const scenarios = computed(() =>
  isZh.value
    ? [
        {
          tag: 'Pro 个人部署（NAS / 家用机 / 云 VPS）',
          title: '部署在个人服务器、NAS 或云 VPS 上的 7×24 随身工作站',
          persona: '适合：独立开发者、高阶工程师、Homelab / NAS / 云服务器重度玩家',
          problem:
            '本地命令行 Coding Agent 一旦合上笔记本就断线；第三方云端托管 Agent 又要把私密代码库、API Key 和长期记忆交给单一厂商黑盒，无法同时调度家里主力机与远程 VPS。',
          solution:
            '一条命令将 Nexus + rho 装在你的 Mac mini、Linux 家用服务器、支持 Docker Compose 的 NAS，或用 Dokploy 托管在个人云 VPS 上。出门在外用手机浏览器或 Telegram 随时派发任务、审批权限；回到桌面在编辑器（ACP）无缝接续；主力开发机作为纯出站 Runner 挂载，零公网端口暴露。',
          flow: [
            '手机浏览器 / Telegram 私聊 / 桌面编辑器 ACP',
            '常驻 NAS 或云 VPS 的 rho + Nexus 内核',
            '统一接入 Claude 5 · GPT-6.2 · Gemini 4 · Kimi · Codex 订阅 · 本地显卡模型',
            '主力开发机 / 远程容器 Runner（纯出站 HTTPS 领任务）',
          ],
          metrics: ['合上笔记本任务继续跑', '支持局域网直连或 Dokploy HTTPS', '自带解锁密码 / Nexus 登录保护'],
        },
        {
          tag: '团队多用户 · SSO · 预算管控',
          title: '像私有化 GitLab / Discourse 一样服务整个团队，管住身份与账单',
          persona: '适合：技术团队负责人、创业公司 CTO、内部 AI 平台管理员',
          problem:
            '团队各自购买订阅或共享裸 API Key 既无法与公司账号体系打通，也经常因为某个失控循环一夜烧穿账单；而公有云席位制昂贵且代码外流。',
          solution:
            'Nexus 原生支持多成员协作、企业单点登录（OIDC / OAuth 2.0 SSO：GitLab、Google Workspace、Entra ID、Okta、Keycloak 等，支持强制仅 SSO 与群组准入）与三级预算护栏：管理员分配成员周期余额，成员为各自 Agent 设定津贴，每个会话还能单独设置 cost_limit 并在触顶后一键提额续跑。',
          flow: [
            '团队成员通过 OIDC / OAuth 2.0 SSO 登录（含 cmctl 终端设备码）',
            '私有工作区（Private）与全队共享工作区（Account-Wide）协同',
            '成员余额窗口 + Agent 津贴 + 单会话 cost_limit 三级准入守卫',
            '管理员查看 7 日全局用量与延迟分位，不窥探成员私密对话内容',
          ],
          metrics: ['OIDC / OAuth 2.0 企业 SSO + JIT', '成员余额 / Agent 津贴 / 会话限额', '人员离职一键切断会话与凭据'],
        },
        {
          tag: '7×24 静默巡检与定时任务',
          title: '平时静默不打扰、发现真实异常才唤醒人类的值守 Agent',
          persona: '适合：个人项目监控、SRE 值班巡检、定时情报汇总与日常自动化',
          problem:
            '普通定时脚本看不懂复杂上下文，而把普通聊天机器人设为每小时跑一次，又会在正常情况下疯狂刷屏造成噪音疲劳。',
          solution:
            '使用持久化定时任务（Schedules）配合 wake: "passive" 静默模式：Agent 按间隔或每日固定时区在独立子会话自动检查服务状态、PR、日志或外部 MCP 数据源；一切正常时静默写入回执，仅当发现需要处理的异常时调用 set_result_wake("auto") 主动通知主会话或 Telegram，人类还可随时原地接管（Takeover）子会话。',
          flow: [
            'Nexus 定时调度（once / interval / daily 时区）',
            '独立子会话静默运行（wake: passive）',
            '通过 Runner 或人类托管 HTTP MCP OAuth 连接检查业务',
            '正常静默留档 · 异常升级唤醒（auto） · 支持人类一键接管',
          ],
          metrics: ['应用进程离线不丢调度与审批', '零正常态刷屏噪音', '完整保留每次执行的回执与诊断'],
        },
        {
          tag: '群聊 Bot 与多角色子智能体',
          title: '安全接入 Telegram 群组 Topic，并按角色并行委托复杂工程任务',
          persona: '适合：团队群聊协作、社区答疑助手、复杂多步研发与审查工作流',
          problem:
            '把个人 Agent 直接拉进多人 Telegram 群极易发生提示词越权调用 Shell 或串味不同成员的私人记忆；单线程模型对话处理大工程又慢又容易爆上下文。',
          solution:
            '在 rho 中用共享连接绑定多个独立身份的群组/Topic Bot：外部模式自动剥离本机 Shell 与主人隐私记忆，按发言人（Speaker）隔离五层记忆集合，仅开放授权的 HTTP MCP 工具。在重度研发中，主智能体可通过 V8 Code Mode 单轮编排多工具，或派生 worker / planner / explorer / reviewer 子角色并行推进。',
          flow: [
            'WebUI 主智能体（Personal）或受限分身 Bot（Peer）',
            '五层 MemoryCollection（User / Workspace / Conversation / Agent / Speaker）',
            '内嵌 V8 Code Mode 编排 + 派生独立上下文子智能体角色',
            'SQLite 工作区写前快照 + Edited files 行级差异审阅卡片',
          ],
          metrics: ['按 Speaker 动态隔离群成员记忆', '外部 Bot 零宿主机 Shell 暴露', '跨模型切换保留推理思考签名'],
        },
        {
          tag: '三语言 SDK 与自定义产品集成',
          title: '用 Ruby、TypeScript 或 Rust 在你自己的软件里直接复用 Nexus 内核',
          persona: '适合：全栈开发者、自研垂直 Agent 工具作者、内部平台工程师',
          problem:
            '自己基于裸 LLM API 写 Agent 循环，往往要花几个月踩坑：PostgreSQL 会话表设计、长上下文剪枝压缩、缓存前缀字节稳定性、并发工具认领锁、断线重放与计费统计。',
          solution:
            'rho 完全构建在公开的 Agent API v1 之上，零私有特权。你可以直接引入官方 TypeScript（零 HTTP 运行时依赖）、Ruby 或 Rust SDK，以及自动同步的 OpenAPI 3.2 契约，在自己的产品中直接获得有状态 DAG 执行、MCP OAuth 托管、WebRTC 实时终端信令与多模型容灾能力。',
          flow: [
            '你的自研应用 / CLI / 服务后端',
            '@cybros/agent · cybros_agent · cybros-agent',
            'Nexus（持久会话、DAG 编排、自动剪枝压缩、审批挂起、事件重放）',
            '自定义 Runner / 工作区工具提供方池 / InferenceRequest 直接调用',
          ],
          metrics: ['三权分立凭据平面严防越权', 'HTTP 游标重放 + Action Cable 实时流', 'OpenAPI 3.2 实时契约校验'],
        },
      ]
    : [
        {
          tag: 'Pro Self-Host (Home Server / NAS / VPS)',
          title: 'Your 24/7 Personal & Coding Agent on a Home Server, NAS, or Cloud VPS',
          persona: 'For: Pro Developers, Indie Builders, Homelab / NAS / VPS Users',
          problem:
            'Laptop CLI agents die the moment you close the lid, while vendor-hosted cloud agents lock you into one model provider and store your repos, keys, and memories in someone else’s cloud.',
          solution:
            'Deploy Nexus + rho in 5 minutes on a Mac mini, Linux home server, Docker-capable NAS, or a personal cloud VPS (including one-click Dokploy HTTPS). Dispatch work and approve actions from mobile browser or Telegram, code from your editor via ACP, and attach your main workstation as an outbound-only Runner with zero port forwarding.',
          flow: [
            'Mobile Browser / Telegram / Desktop Editor (ACP)',
            'Always-On rho + Nexus on NAS, Home Server, or VPS',
            'Unified Gateway: Claude 5 · GPT-6.2 · Gemini 4 · Kimi · Codex OAuth · Local GPU',
            'Workstation & Container Runners (Outbound HTTPS only)',
          ],
          metrics: ['Keeps running when your laptop sleeps', 'LAN HTTP or Dokploy TLS ready', 'Unlock password or Nexus OAuth gate'],
        },
        {
          tag: 'Team Multi-User · SSO · Budgets',
          title: 'Run It Like Self-Hosted GitLab or Discourse for Your Team—With SSO & Budgets',
          persona: 'For: Engineering Leads, Startup CTOs, Platform Administrators',
          problem:
            'Sharing raw API keys across a team offers no identity audit and lets one runaway loop blow through monthly spend, while per-seat cloud harnesses keep your code outside your network.',
          solution:
            'Onboard your team with OIDC / OAuth 2.0 Single Sign-On (GitLab, Google Workspace, Entra ID, Okta, Keycloak—supporting enforced SSO-only mode, JIT provisioning, group checks, and cmctl device login), Private vs. Account-Wide Workspaces, and three-tier cost controls: Human balances, Agent allowances, and per-Conversation cost_limit guards.',
          flow: [
            'Team Sign-In via OIDC / OAuth 2.0 SSO (Browser & cmctl CLI)',
            'Private & Account-Wide Workspaces + Concealing Conversation ACLs',
            'Human Balance Windows + Steward Agent Allowances + Conversation Caps',
            '7-Day Aggregate Usage & Latency Analytics (Zero Admin Content Snooping)',
          ],
          metrics: ['OIDC / OAuth 2.0 SSO + Group Gating', '3-Tier Cost & Allowance Ledgers', 'Instant Credential Fencing on Offboarding'],
        },
        {
          tag: '24/7 Quiet Scheduled Patrols',
          title: 'Scheduled Agents That Stay Quiet When Healthy and Escalate on Anomalies',
          persona: 'For: Service Monitoring, Repo Hygiene, Daily Digests & Ops Checks',
          problem:
            'Rigid cron scripts cannot reason over logs or diffs, while naive scheduled chat bots spam notifications every hour even when nothing changed.',
          solution:
            'Create durable Schedules with wake: "passive". Nexus launches isolated child runs on exact intervals or daily timezones across restarts: healthy checks record a silent receipt, while real issues call set_result_wake("auto") to wake your main conversation or Telegram—where you can take over the child conversation in place.',
          flow: [
            'Nexus Scheduler (once / interval / daily timezone)',
            'Quiet Child Execution (wake: passive)',
            'Inspect via Runners or Human-Owned HTTP MCP OAuth Connections',
            'Silent Receipt if Healthy · Auto-Wake Escalation · Human Takeover',
          ],
          metrics: ['Survives daemon & worker restarts', 'Zero notification noise when green', 'Full per-occurrence execution history'],
        },
        {
          tag: 'Telegram Bots & Subagent Swarms',
          title: 'Safe Multi-User Telegram Bots & Parallel Subagent Role Delegation',
          persona: 'For: Team Chat Channels, Support Topics & Multi-Step Engineering',
          problem:
            'Wiring a personal coding agent into a group chat risks exposing local shell commands and leaking private notes across senders.',
          solution:
            'Bind dedicated Bot identities in rho to specific Telegram chats or topics over shared connections. External-audience Bots strip local shell tools, resolve 5-scope MemoryCollections per Speaker, and enforce glob rules over selected MCP tools—while engineering sessions use JS Code Mode and worker / planner / explorer / reviewer subagents.',
          flow: [
            'WebUI Personal Agent (Personal) or Scoped Peer Bots (Peer)',
            '5-Scope MemoryCollections (User, Workspace, Conversation, Agent, Speaker)',
            'Embedded V8 Code Mode + Scoped Subagent Role Delegation',
            'Automatic SQLite File Checkpoints + Line-Level Diff Review Cards',
          ],
          metrics: ['Per-Speaker isolated memory', 'Zero host shell on external Bots', 'Preserved reasoning across model switches'],
        },
        {
          tag: 'SDKs & Custom Agent Products',
          title: 'Build Your Own Agents in TypeScript, Ruby, or Rust Without Reinventing State',
          persona: 'For: Full-Stack Engineers, Tool Authors & Vertical AI Builders',
          problem:
            'Building production agents on raw LLM APIs means spending months writing Postgres turn storage, context compaction, cache-prefix alignment, claim locks, and event replay.',
          solution:
            'rho uses zero private kernel hooks—everything runs on the public Agent API v1. Use the official TypeScript (zero HTTP runtime deps), Ruby, or Rust SDKs and auto-synced OpenAPI 3.2 to ship custom UIs, microservice tool providers, or direct InferenceRequest calls.',
          flow: [
            'Your Custom App, CLI, or Backend Service',
            '@cybros/agent · cybros_agent · cybros-agent',
            'Nexus (Durable Conversations, DAG Runs, Compaction, Approvals, Feeds)',
            'Custom Runners, Tool Provider Pools & Direct InferenceRequests',
          ],
          metrics: ['Three mint-frozen credential planes', 'HTTP cursor replay + Cable live streams', 'Auto-verified OpenAPI 3.2'],
        },
      ],
)

const activeCodeTab = ref<'stack' | 'rho' | 'ts' | 'ruby' | 'rust'>('stack')
const codeTabs = [
  { id: 'stack', label: '1. Docker / NAS / VPS' },
  { id: 'rho', label: '2. rho CLI' },
  { id: 'ts', label: '3. TypeScript SDK' },
  { id: 'ruby', label: '4. Ruby SDK' },
  { id: 'rust', label: '5. Rust SDK' },
] as const

const codeSnippets: Record<(typeof codeTabs)[number]['id'], { title: string; code: string }> = {
  stack: {
    title: 'Deploy PostgreSQL + Nexus + rho on a personal server, NAS, or cloud VM',
    code: `# Interactive setup (supports localhost or LAN / NAS IP out of the box)
curl -fsSL https://raw.githubusercontent.com/jasl/cybros.ai/main/install/stack/install.sh | sh

# Or specify a custom NAS volume directory directly:
curl -fsSL https://raw.githubusercontent.com/jasl/cybros.ai/main/install/stack/install.sh | \\
  sh -s -- --dir /volume1/docker/cybros

# Check health, URLs, backups, and rolling updates anytime
./cybros status && ./cybros instructions`,
  },
  rho: {
    title: 'Run cowork tasks, acceptance loops, and background processes with rho',
    code: `# Inspect connected Nexus, active model, fallback chain, and runner tools
rho status

# Run an autonomous coding task gated by an acceptance test command
rho run "Fix failing pagination edge cases and update specs" \\
  --until "bundle exec rails test test/controllers" \\
  --attempts 3`,
  },
  ts: {
    title: 'Drive durable conversations from Node.js with @cybros/agent (zero HTTP deps)',
    code: `import { APIKeyCredentials, Client } from "@cybros/agent"

const creds = APIKeyCredentials.from({ memberKey: process.env.CYBROS_MEMBER_KEY! })
const client = new Client({ baseURL: "https://nexus.example.com", credentialProvider: creds.provider("member") })

const ws = await client.workspaces.create({ name: "Release Triage" })
const chat = ws.conversation((await ws.conversations.create({ title: "Nightly Audit" })).public_id)

const input = await chat.inputs.create({
  kind: "direct_reply",
  delivery_mode: "queue",
  text: "Summarize anomalies from the latest deployment metrics.",
  model: { model: "anthropic/claude-sonnet-5-5" },
})
const settled = await chat.inputExecution(input.public_id).wait()`,
  },
  ruby: {
    title: 'Author configurations, conversations, and tools in Ruby with cybros_agent',
    code: `require "cybros_agent"

client = CybrosAgent::Client.new(
  base_url: "https://nexus.example.com",
  credential: ENV.fetch("CYBROS_MEMBER_KEY")
)

workspace = client.workspaces.create(name: "Engineering", idempotency_key: SecureRandom.uuid)
chat = client.workspace(workspace.public_id).conversations.create_context(title: "Architecture Review")

accepted = chat.inputs.create(
  kind: "direct_reply",
  delivery_mode: "queue",
  text: "Review open migrations for locking risks.",
  model: "openai_api/gpt-6.2-sol",
  idempotency_key: SecureRandom.uuid
)
turn = chat.input_execution(accepted.public_id).wait`,
  },
  rust: {
    title: 'Embed high-reliability async agent workflows in Rust with cybros-agent',
    code: `use cybros_agent::{Client, CreateConversation, CreateInput, CreateWorkspace, DeliveryMode, InputKind};

let client = Client::new("https://nexus.example.com", std::env::var("CYBROS_MEMBER_KEY")?)?;
let ws = client.workspaces().create(&CreateWorkspace::new("Ops Automation"), "ws-1").await?;
let scope = client.workspace(&ws.public_id)?;
let convo = scope.conversations().create(&CreateConversation::default(), "conv-1").await?;
let chat = scope.conversation(&convo.public_id)?;

let input = chat.inputs().create(
    &CreateInput::new(InputKind::DirectReply, DeliveryMode::Queue)
        .text("Verify backup integrity across staging runners."),
    "in-1",
).await?;
let outcome = chat.execution(&input.public_id).wait().await?;`,
  },
}
</script>

<template>
  <MarketingShell :lang="lang" active="home">
    <!-- HERO -->
    <section class="cy-section cy-grid-backdrop" style="padding-top: 64px; padding-bottom: 64px;">
      <div class="cy-container">
        <div class="cy-hero-layout">
          <div class="cy-hero-copy">
            <span class="cy-eyebrow">
              <span class="cy-eyebrow-dot" />
              {{
                isZh
                  ? '面向 PRO 个人服务器 / NAS / 云 VPS 与多用户团队的托管 AGENT 平台'
                  : 'SELF-HOSTED MANAGED AGENTS · FOR PRO SERVERS, NAS & TEAMS'
              }}
            </span>

            <h1 class="cy-h1">
              {{
                isZh
                  ? '在你自己的服务器与团队空间里，跑满血的生产级 Agent。'
                  : 'Your Own Managed Agent Platform—From Home NAS to Team Cloud.'
              }}
            </h1>

            <p class="cy-lead" style="margin-bottom: 26px;">
              {{
                isZh
                  ? '像部署私有 GitLab 或 Discourse 一样简单：装在个人服务器、NAS 或云 VPS 上，开机即获全天候在线的个人与编程智能体 rho；扩展到团队时，原生自带多用户共享工作区、OIDC/OAuth 2.0 单点登录（SSO）、三级成本预算管理与纯出站多机 Runner。'
                  : 'Deploy as easily as GitLab or Discourse on your home server, NAS, or cloud VPS. Get rho—an always-on personal and coding agent—on day one, plus multi-user workspaces, OIDC/OAuth 2.0 SSO, granular budget ledgers, and outbound-only Runners for your whole team.'
              }}
            </p>

            <div class="cy-btn-row" style="margin-bottom: 22px;">
              <a :href="`${prefix}/get-started/install`" class="cy-btn cy-btn-emerald">
                {{ isZh ? '5 分钟快速安装' : 'Install in 5 Minutes' }} →
              </a>
              <a :href="`${prefix}/use-cases`" class="cy-btn cy-btn-primary">
                {{ isZh ? '查看 Pro 个人与团队场景' : 'Pro & Team Use Cases' }}
              </a>
              <a :href="`${prefix}/docs`" class="cy-btn cy-btn-secondary">
                {{ isZh ? '阅读中文文档' : 'Read Documentation' }}
              </a>
            </div>

            <!-- One-line installer box -->
            <div class="cy-install-bar">
              <span class="cy-install-prompt">$</span>
              <code class="cy-install-code">{{ installCmd }}</code>
              <button type="button" class="cy-install-copy" @click="copyInstall">
                {{ copied ? (isZh ? '已复制' : 'Copied') : isZh ? '复制' : 'Copy' }}
              </button>
            </div>
            <p style="font-size: 12.5px; color: var(--cy-ink-muted); margin: 10px 0 0; line-height: 1.55;">
              {{
                isZh
                  ? '支持 Linux (amd64 / arm64)、群晖/绿联/TrueNAS Docker、macOS 与 Dokploy 云服务器 · 宿主机零 Ruby/Node 依赖'
                  : 'Runs on Linux (amd64 / arm64), NAS Docker Compose, macOS & Dokploy VPS · Zero host Ruby/Node needed'
              }}
            </p>
          </div>

          <!-- Architectural Schematic Card -->
          <div class="cy-arch-card">
            <div class="cy-arch-header">
              <span style="font-weight: 700; color: var(--cy-ink);">
                {{ isZh ? 'Cybros 分层架构（工作站零入站端口）' : 'Cybros Runtime Topology (Zero Inbound Ports)' }}
              </span>
              <span class="cy-badge cy-badge-emerald">Single Account · Multi-User</span>
            </div>

            <div class="cy-arch-stack">
              <div class="cy-arch-layer">
                <div class="cy-arch-label">{{ isZh ? '多端触点与智能体应用层' : 'SURFACES & AGENT POLICY' }}</div>
                <div class="cy-arch-pills">
                  <span class="cy-arch-pill cy-arch-pill-strong">rho (WebUI · Telegram · CLI · ACP)</span>
                  <span class="cy-arch-pill">{{ isZh ? '自研 Agent (TS / Ruby / Rust SDK)' : 'Custom Agents (TS / Ruby / Rust)' }}</span>
                </div>
              </div>

              <div class="cy-arch-connector">
                <span>▲ ▼ {{ isZh ? 'SSO 登录 · Agent API v1 · 持久游标事件流' : 'SSO Auth · Agent API v1 · Durable Feeds' }}</span>
              </div>

              <div class="cy-arch-layer cy-arch-layer-kernel">
                <div style="display: flex; flex-wrap: wrap; justify-content: space-between; align-items: center; gap: 8px; margin-bottom: 8px;">
                  <div class="cy-arch-label" style="color: var(--cy-emerald); margin: 0;">NEXUS KERNEL &amp; GATEWAY</div>
                  <span class="cy-badge cy-badge-emerald">PostgreSQL 18</span>
                </div>
                <div class="cy-arch-kernel-grid">
                  <span>{{ isZh ? '多用户工作区与会话 ACL' : 'Workspaces & Concealing ACLs' }}</span>
                  <span>{{ isZh ? 'OIDC / OAuth 2.0 企业 SSO' : 'OIDC / OAuth 2.0 SSO' }}</span>
                  <span>{{ isZh ? '成员余额 · 津贴 · 会话限额' : 'Balances, Allowances & Caps' }}</span>
                  <span>{{ isZh ? 'DAG 任务图与审批规则' : 'DAG Runs & Approval Globs' }}</span>
                  <span>{{ isZh ? '五层记忆集合与自动压缩' : '5-Scope Memory & Compaction' }}</span>
                  <span>{{ isZh ? '静默/自动定时巡检 + 人类接管' : 'Quiet Schedules & Takeover' }}</span>
                  <span>{{ isZh ? '托管 HTTP MCP (OAuth 2.1)' : 'Managed HTTP MCP (OAuth)' }}</span>
                  <span>{{ isZh ? '中英双语管理与恢复控制台' : 'EN / 简体中文 Work Console' }}</span>
                </div>
              </div>

              <div class="cy-arch-split">
                <div class="cy-arch-branch">
                  <div class="cy-arch-connector-sm">▲ {{ isZh ? '纯出站 HTTPS 领取任务' : 'Outbound HTTPS Inbox' }}</div>
                  <div class="cy-arch-subbox">
                    <strong>{{ isZh ? 'Runners & 工具提供方' : 'Runners & Tool Providers' }}</strong>
                    <small>{{ isZh ? 'NAS 本地容器 · 个人开发机 · GPU 主机 · WebRTC 终端' : 'NAS Container · Dev Laptops · GPU Hosts · WebRTC PTY' }}</small>
                  </div>
                </div>
                <div class="cy-arch-branch">
                  <div class="cy-arch-connector-sm">▼ {{ isZh ? '跨模型推理保留与故障转移' : 'Reasoning Handoff & Fallback' }}</div>
                  <div class="cy-arch-subbox">
                    <strong>{{ isZh ? '统一多厂商模型网关' : 'Multi-Vendor Model Gateway' }}</strong>
                    <small>OpenAI 6.2 · Claude 5 · Gemini 4 · Kimi · Codex · Local</small>
                  </div>
                </div>
              </div>
            </div>
          </div>
        </div>
      </div>
    </section>

    <!-- TWO CORE AUDIENCES: PRO INDIVIDUALS & MULTI-USER TEAMS -->
    <section class="cy-section">
      <div class="cy-container">
        <div style="max-width: 800px; margin-bottom: 36px;">
          <span class="cy-eyebrow">{{ isZh ? '为谁而设计' : 'Built for Pro Builders & High-Trust Teams' }}</span>
          <h2 class="cy-h2">
            {{
              isZh
                ? '既能单枪匹马跑在你的 NAS / 云服务器上，也能支撑整个团队共享模型与预算。'
                : 'Effortless on a Personal NAS or VPS. Governed Ready for Your Whole Team.'
            }}
          </h2>
          <p class="cy-lead">
            {{
              isZh
                ? '不需要庞大的 K8s 运维团队，也不必忍受公有云托管沙箱的厂商绑定与隐私顾虑。一套架构同时满足个人极客的 24 小时自动化与团队的多人治理需求。'
                : 'No Kubernetes sprawl, and no handing your code and keys to a single-vendor cloud sandbox. One clean installation scales from a solo power user to a multi-user organization.'
            }}
          </p>
        </div>

        <div class="cy-three-grid">
          <div class="cy-card">
            <span class="cy-badge cy-badge-emerald" style="margin-bottom: 14px;">01 · Pro Personal Server / NAS / VPS</span>
            <h3 class="cy-h3">{{ isZh ? 'Pro 个人用户的全天候私有 AI 中枢' : '24/7 Personal Hub on NAS, Home Lab & VPS' }}</h3>
            <p style="color: var(--cy-ink-secondary); line-height: 1.65; margin: 0;">
              {{
                isZh
                  ? '部署在家用主机、NAS 或云 VPS（支持局域网直连或 Dokploy HTTPS）。合上电脑后任务照常推进，通过手机 Web、Telegram 或桌面编辑器随时操控，统一纳管你的 API Key、Codex 订阅与本地开源模型。'
                  : 'Install on a Mac mini, Linux NAS, or Dokploy cloud VPS. Tasks keep running when your laptop closes; steer from mobile Web, Telegram, or your editor while unifying API keys, Codex subscriptions, and local GPUs.'
              }}
            </p>
          </div>

          <div class="cy-card">
            <span class="cy-badge cy-badge-amber" style="margin-bottom: 14px;">02 · Team SSO &amp; Multi-User Budgets</span>
            <h3 class="cy-h3">{{ isZh ? '团队级多用户、SSO 登录与三级预算管理' : 'Multi-User Workspaces, SSO & Budget Caps' }}</h3>
            <p style="color: var(--cy-ink-secondary); line-height: 1.65; margin: 0;">
              {{
                isZh
                  ? '内置 OIDC / OAuth 2.0 企业单点登录（GitLab、Google、Entra ID、Okta、Keycloak）、私有与全队共享工作区、会话级隐身权限，以及「成员余额 + Agent 津贴 + 单会话限额」三级成本防线。'
                  : 'Built-in OIDC / OAuth 2.0 SSO, private and account-wide workspaces, concealing conversation ACLs, and three-tier spend governance: member balances, agent allowances, and per-conversation cost limits.'
              }}
            </p>
          </div>

          <div class="cy-card">
            <span class="cy-badge" style="margin-bottom: 14px;">03 · Day-1 rho + Multi-Language SDKs</span>
            <h3 class="cy-h3">{{ isZh ? '开箱即用 rho，按需用三语言 SDK 深度定制' : 'Day-One rho + TypeScript, Ruby & Rust SDKs' }}</h3>
            <p style="color: var(--cy-ink-secondary); line-height: 1.65; margin: 0;">
              {{
                isZh
                  ? '第一天直接用 rho 完成代码开发（快照回滚、V8 Code Mode、ACP 智能体委托）与全天候日常助理工作；需要接入自有业务时，用官方 Ruby、TypeScript、Rust SDK 对接同一套 Nexus。'
                  : 'Use rho immediately for coding cowork (SQLite checkpoints, V8 Code Mode, ACP delegation) and daily personal ops—then build custom agents and runners on the exact same Nexus with official SDKs.'
              }}
            </p>
          </div>
        </div>
      </div>
    </section>

    <!-- INTERACTIVE USE-CASE EXPLORER -->
    <section class="cy-section" style="background: var(--cy-bg-subtle);">
      <div class="cy-container">
        <div style="display: flex; flex-wrap: wrap; justify-content: space-between; align-items: flex-end; gap: 16px; margin-bottom: 28px;">
          <div style="max-width: 720px; min-width: 0;">
            <span class="cy-eyebrow">{{ isZh ? '五大真实使用场景' : 'Core Usage Scenarios' }}</span>
            <h2 class="cy-h2">
              {{ isZh ? '从个人 NAS/VPS 随身助理，到多成员团队协同与开发集成' : 'How Pro Users, Teams, and Developers Use Cybros Every Day' }}
            </h2>
          </div>
          <a :href="`${prefix}/use-cases`" class="cy-btn cy-btn-secondary">
            {{ isZh ? '查看详细场景蓝图 →' : 'All Scenario Blueprints →' }}
          </a>
        </div>

        <div class="cy-scenario-tabs" role="tablist">
          <button
            v-for="(item, idx) in scenarios"
            :key="idx"
            type="button"
            role="tab"
            :aria-selected="activeScenario === idx"
            class="cy-scenario-tab"
            :class="{ 'is-active': activeScenario === idx }"
            @click="activeScenario = idx"
          >
            <span class="cy-scenario-tab-num">0{{ idx + 1 }}</span>
            <span>{{ item.tag }}</span>
          </button>
        </div>

        <div class="cy-card cy-scenario-panel">
          <div class="cy-scenario-grid">
            <div>
              <div style="font-size: 13px; font-weight: 650; color: var(--cy-emerald); margin-bottom: 8px;">
                {{ scenarios[activeScenario].persona }}
              </div>
              <h3 style="font-size: 1.4rem; font-weight: 750; letter-spacing: -0.02em; margin: 0 0 18px; color: var(--cy-ink);">
                {{ scenarios[activeScenario].title }}
              </h3>

              <div class="cy-problem-box">
                <strong>{{ isZh ? '常见痛点：' : 'The Bottleneck: ' }}</strong>
                <span>{{ scenarios[activeScenario].problem }}</span>
              </div>

              <div class="cy-solution-box">
                <strong>{{ isZh ? 'Cybros 方案：' : 'How Cybros Runs It: ' }}</strong>
                <span>{{ scenarios[activeScenario].solution }}</span>
              </div>
            </div>

            <div class="cy-flow-box">
              <div style="font-family: var(--vp-font-family-mono); font-size: 11.5px; text-transform: uppercase; letter-spacing: 0.08em; color: var(--cy-ink-muted); margin-bottom: 14px;">
                {{ isZh ? '运行链路' : 'Execution Flow' }}
              </div>
              <ol class="cy-flow-steps">
                <li v-for="(step, sIdx) in scenarios[activeScenario].flow" :key="sIdx">
                  <span class="cy-flow-index">{{ sIdx + 1 }}</span>
                  <span>{{ step }}</span>
                </li>
              </ol>

              <div class="cy-metrics-strip">
                <div v-for="(m, mIdx) in scenarios[activeScenario].metrics" :key="mIdx" class="cy-metric-chip">
                  ✓ {{ m }}
                </div>
              </div>
            </div>
          </div>
        </div>
      </div>
    </section>

    <!-- CODE & ONBOARDING TABS -->
    <section class="cy-section">
      <div class="cy-container">
        <div style="max-width: 760px; margin-bottom: 28px;">
          <span class="cy-eyebrow">{{ isZh ? '从一键安装到多语言 SDK' : 'From One-Command Install to Multi-Language SDKs' }}</span>
          <h2 class="cy-h2">
            {{ isZh ? '5 分钟装好默认套件，随时用三语言 SDK 扩展能力' : 'Start with the Default Bundle. Extend with Typed SDKs.' }}
          </h2>
          <p class="cy-lead">
            {{
              isZh
                ? 'rho 完全构建在 Nexus 公开的 Agent API 之上，没有任何私有后门。你在 rho 中看到的每一项能力，都可以通过 Ruby、TypeScript、Rust SDK 或标准 HTTP 契约直接调用。'
                : 'rho uses zero private kernel hooks—it is built strictly on Nexus’s public APIs. Every capability rho has is available to your own TypeScript, Ruby, Rust, or HTTP applications.'
            }}
          </p>
        </div>

        <div class="cy-code-tabs" role="tablist">
          <button
            v-for="tab in codeTabs"
            :key="tab.id"
            type="button"
            role="tab"
            :aria-selected="activeCodeTab === tab.id"
            class="cy-code-tab"
            :class="{ 'is-active': activeCodeTab === tab.id }"
            @click="activeCodeTab = tab.id"
          >
            {{ tab.label }}
          </button>
        </div>

        <div class="cy-code-shell">
          <div class="cy-code-header">
            <span>{{ codeSnippets[activeCodeTab].title }}</span>
            <a :href="activeCodeTab === 'stack' || activeCodeTab === 'rho' ? `${prefix}/use/` : `${prefix}/build/`" style="color: #34d399; text-decoration: none; font-weight: 600;">
              {{ isZh ? '查看对应指南 →' : 'Open Guide →' }}
            </a>
          </div>
          <pre class="cy-code-body"><code>{{ codeSnippets[activeCodeTab].code }}</code></pre>
        </div>
      </div>
    </section>

    <!-- COMPARISON SNAPSHOT -->
    <section class="cy-section" style="background: var(--cy-bg-subtle);">
      <div class="cy-container">
        <div style="display: flex; flex-wrap: wrap; justify-content: space-between; align-items: flex-end; gap: 16px; margin-bottom: 28px;">
          <div style="max-width: 720px; min-width: 0;">
            <span class="cy-eyebrow">{{ isZh ? '生态定位对比' : 'How Cybros Compares' }}</span>
            <h2 class="cy-h2">
              {{ isZh ? '对比公有云托管 Agent、自研框架与单机 CLI' : 'Compared to Hosted Agent Clouds & DIY Frameworks' }}
            </h2>
          </div>
          <a :href="`${prefix}/compare`" class="cy-btn cy-btn-secondary">
            {{ isZh ? '阅读深度对比与概念映射 →' : 'Full Comparison & Concept Map →' }}
          </a>
        </div>

        <div class="cy-table-wrap">
          <table class="cy-compare-table">
            <thead>
              <tr>
                <th>{{ isZh ? '能力维度' : 'Dimension' }}</th>
                <th>{{ isZh ? '公有云托管 Harness (Claude / OpenAI)' : 'Hosted Managed Agents (Claude / OpenAI)' }}</th>
                <th>{{ isZh ? '进程内开发框架 (LangGraph / 裸 SDK)' : 'DIY Agent Libraries (LangGraph / Raw SDKs)' }}</th>
                <th class="is-cybros">Cybros (Nexus + rho + Runners)</th>
              </tr>
            </thead>
            <tbody>
              <tr>
                <td><strong>{{ isZh ? '部署位置与数据主权' : 'Deployment & Data Residency' }}</strong></td>
                <td>{{ isZh ? '存储在厂商云端（通常不支持 ZDR）' : 'Vendor cloud state (typically no ZDR)' }}</td>
                <td>{{ isZh ? '需自建数据库与恢复机制' : 'You design & maintain storage' }}</td>
                <td class="is-cybros">{{ isZh ? '个人服务器 / NAS / 云 VPS 自托管 PostgreSQL' : 'Self-hosted on Home Server, NAS, or Cloud VPS' }}</td>
              </tr>
              <tr>
                <td><strong>{{ isZh ? '模型供应商与推理接续' : 'Models & Reasoning Continuity' }}</strong></td>
                <td>{{ isZh ? '严格绑定单一模型厂商' : 'Locked to single model vendor' }}</td>
                <td>{{ isZh ? '切换模型易丢失思考签名与缓存' : 'Manual per-provider wire glue' }}</td>
                <td class="is-cybros">{{ isZh ? '10+ 厂商与订阅 + 跨模型推理保留 + 有序回退' : 'Multi-vendor + Codex OAuth + reasoning preservation' }}</td>
              </tr>
              <tr>
                <td><strong>{{ isZh ? '工具与机器连接方式' : 'Machine & Tool Execution' }}</strong></td>
                <td>{{ isZh ? '云端黑盒沙箱或复杂穿透' : 'Cloud sandbox or custom worker' }}</td>
                <td>{{ isZh ? '耦合在应用进程内，重启丢状态' : 'In-process; restarts drop state' }}</td>
                <td class="is-cybros">{{ isZh ? '多机纯出站 Runner + 人类托管 HTTP MCP OAuth' : 'Outbound-only Runners + Managed HTTP MCP OAuth' }}</td>
              </tr>
              <tr>
                <td><strong>{{ isZh ? '开箱即用成品 Agent' : 'Day-1 Ready Agent' }}</strong></td>
                <td>{{ isZh ? '仅 API，需自行开发前端与渠道' : 'API only; bring your own UI & bots' }}</td>
                <td>{{ isZh ? '无，所有界面从零编写' : 'None; build UI, CLI & bots yourself' }}</td>
                <td class="is-cybros">{{ isZh ? '内置完整 rho（WebUI、Telegram、ACP、CLI）' : 'Ships rho (WebUI, Telegram, Editor ACP, CLI)' }}</td>
              </tr>
              <tr>
                <td><strong>{{ isZh ? '多用户团队治理（SSO / 预算）' : 'Team SSO & Budget Controls' }}</strong></td>
                <td>{{ isZh ? '厂商侧粗粒度 API 账单' : 'Vendor console API billing' }}</td>
                <td>{{ isZh ? '需完全自研登录、权限与计费账本' : 'Build SSO, ACLs & ledgers from scratch' }}</td>
                <td class="is-cybros">{{ isZh ? 'OIDC/OAuth2 SSO、共享工作区、余额/津贴/会话限额' : 'OIDC/OAuth2 SSO, Workspaces, Balances & Session Caps' }}</td>
              </tr>
            </tbody>
          </table>
        </div>
      </div>
    </section>

    <!-- CALL TO ACTION -->
    <section class="cy-section" style="border-bottom: none;">
      <div class="cy-container">
        <div class="cy-cta-banner">
          <div style="min-width: 0;">
            <span class="cy-eyebrow" style="margin-bottom: 12px;">{{ isZh ? '准备好部署你自己的 Cybros 了吗？' : 'Ready to Deploy Your Own Cybros?' }}</span>
            <h2 class="cy-h2" style="margin-top: 8px;">
              {{ isZh ? '5 分钟在个人服务器或 NAS 跑起来，随时平滑扩展到团队协作。' : 'Up in 5 Minutes on a Personal Server or NAS. Ready for Your Team.' }}
            </h2>
            <p style="color: var(--cy-ink-secondary); max-width: 640px; line-height: 1.65; margin: 0;">
              {{
                isZh
                  ? '中英文完整文档已就绪：从安装套件、上手第一个智能体 rho、配置团队 SSO 与预算，到使用三语言 SDK 开发自定义 Agent。'
                  : 'Complete bilingual guides take you from installing the stack and onboarding to rho, to configuring team SSO, budgets, and custom SDK integrations.'
              }}
            </p>
          </div>
          <div class="cy-btn-row">
            <a :href="`${prefix}/get-started/install`" class="cy-btn cy-btn-emerald">
              {{ isZh ? '立即安装部署' : 'Install the Stack' }} →
            </a>
            <a :href="`${prefix}/docs`" class="cy-btn cy-btn-secondary">
              {{ isZh ? '浏览完整中文文档' : 'Browse Documentation' }}
            </a>
            <a :href="`${prefix}/enterprise`" class="cy-btn cy-btn-secondary">
              {{ isZh ? '私有部署 · SSO · 预算' : 'Self-Host · SSO · Budgets' }}
            </a>
          </div>
        </div>
      </div>
    </section>
  </MarketingShell>
</template>

<style scoped>
.cy-hero-layout {
  display: grid;
  grid-template-columns: minmax(0, 1.12fr) minmax(0, 0.98fr);
  gap: 40px;
  align-items: center;
}

.cy-hero-layout > * {
  min-width: 0;
}

@media (max-width: 980px) {
  .cy-hero-layout {
    grid-template-columns: minmax(0, 1fr);
    gap: 32px;
  }
}

.cy-hero-copy {
  min-width: 0;
  max-width: 100%;
}

.cy-install-bar {
  display: flex;
  align-items: center;
  gap: 10px;
  width: 100%;
  max-width: 660px;
  min-width: 0;
  background: var(--cy-bg-code);
  border: 1px solid #28303d;
  border-radius: 10px;
  padding: 10px 10px 10px 14px;
  box-shadow: var(--cy-shadow-sm);
  overflow: hidden;
}

.cy-install-prompt {
  color: #34d399;
  font-family: var(--vp-font-family-mono);
  font-weight: 700;
  user-select: none;
  flex-shrink: 0;
}

.cy-install-code {
  flex: 1 1 0%;
  min-width: 0;
  font-family: var(--vp-font-family-mono);
  font-size: 12.5px;
  color: #e6edf3;
  overflow-x: auto;
  -webkit-overflow-scrolling: touch;
  white-space: nowrap;
}

.cy-install-copy {
  background: #1f2633;
  color: #e6edf3;
  border: 1px solid #323c4e;
  border-radius: 6px;
  padding: 6px 11px;
  font-size: 12px;
  font-weight: 600;
  cursor: pointer;
  white-space: nowrap;
  flex-shrink: 0;
}

.cy-install-copy:hover {
  border-color: #34d399;
  color: #34d399;
}

.cy-arch-card {
  width: 100%;
  max-width: 100%;
  min-width: 0;
  background: var(--cy-bg-elevated);
  border: 1px solid var(--cy-border-strong);
  border-radius: 14px;
  padding: 20px;
  box-shadow: var(--cy-shadow-md);
}

@media (max-width: 640px) {
  .cy-arch-card {
    padding: 16px;
  }
}

.cy-arch-header {
  display: flex;
  flex-wrap: wrap;
  justify-content: space-between;
  align-items: center;
  gap: 8px;
  padding-bottom: 12px;
  margin-bottom: 14px;
  border-bottom: 1px solid var(--cy-border);
  font-size: 13.5px;
}

.cy-arch-stack {
  display: flex;
  flex-direction: column;
  gap: 8px;
  min-width: 0;
}

.cy-arch-layer {
  border: 1px solid var(--cy-border);
  background: var(--cy-bg-subtle);
  border-radius: 10px;
  padding: 13px;
  min-width: 0;
}

.cy-arch-layer-kernel {
  background: var(--cy-emerald-soft);
  border-color: var(--cy-emerald-border);
}

.cy-arch-label {
  font-family: var(--vp-font-family-mono);
  font-size: 11px;
  font-weight: 700;
  letter-spacing: 0.06em;
  color: var(--cy-ink-muted);
  margin-bottom: 8px;
}

.cy-arch-pills {
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
}

.cy-arch-pill {
  font-size: 12px;
  font-weight: 600;
  padding: 5px 10px;
  border-radius: 6px;
  background: var(--cy-bg-elevated);
  border: 1px solid var(--cy-border);
  color: var(--cy-ink-secondary);
  max-width: 100%;
  overflow-wrap: anywhere;
}

.cy-arch-pill-strong {
  border-color: var(--cy-emerald-border);
  color: var(--cy-ink);
}

.cy-arch-connector {
  text-align: center;
  font-family: var(--vp-font-family-mono);
  font-size: 11px;
  color: var(--cy-ink-muted);
  padding: 2px 0;
  overflow-wrap: anywhere;
}

.cy-arch-kernel-grid {
  display: grid;
  grid-template-columns: repeat(2, minmax(0, 1fr));
  gap: 6px;
}

.cy-arch-kernel-grid span {
  min-width: 0;
  font-size: 12px;
  font-weight: 600;
  padding: 6px 9px;
  border-radius: 6px;
  background: var(--cy-bg-elevated);
  border: 1px solid var(--cy-border);
  color: var(--cy-ink);
  overflow-wrap: break-word;
}

@media (max-width: 520px) {
  .cy-arch-kernel-grid {
    grid-template-columns: minmax(0, 1fr);
  }
}

.cy-arch-split {
  display: grid;
  grid-template-columns: repeat(2, minmax(0, 1fr));
  gap: 10px;
}

.cy-arch-split > * {
  min-width: 0;
}

@media (max-width: 560px) {
  .cy-arch-split {
    grid-template-columns: minmax(0, 1fr);
  }
}

.cy-arch-connector-sm {
  font-family: var(--vp-font-family-mono);
  font-size: 11px;
  color: var(--cy-ink-muted);
  text-align: center;
  margin-bottom: 6px;
}

.cy-arch-subbox {
  background: var(--cy-bg-subtle);
  border: 1px solid var(--cy-border);
  border-radius: 9px;
  padding: 11px 12px;
  display: flex;
  flex-direction: column;
  gap: 4px;
  min-width: 0;
}

.cy-arch-subbox strong {
  font-size: 12.5px;
  color: var(--cy-ink);
}

.cy-arch-subbox small {
  font-size: 11.5px;
  color: var(--cy-ink-muted);
  line-height: 1.45;
  overflow-wrap: break-word;
}

.cy-three-grid {
  display: grid;
  grid-template-columns: repeat(3, minmax(0, 1fr));
  gap: 20px;
}

.cy-three-grid > * {
  min-width: 0;
}

@media (max-width: 900px) {
  .cy-three-grid {
    grid-template-columns: minmax(0, 1fr);
  }
}

.cy-scenario-tabs {
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
  margin-bottom: 18px;
}

.cy-scenario-tab {
  display: inline-flex;
  align-items: center;
  gap: 8px;
  padding: 9px 14px;
  border-radius: 8px;
  border: 1px solid var(--cy-border);
  background: var(--cy-bg-elevated);
  color: var(--cy-ink-secondary);
  font-size: 13px;
  font-weight: 650;
  cursor: pointer;
  max-width: 100%;
  text-align: left;
  transition: all 0.15s ease;
}

.cy-scenario-tab:hover {
  border-color: var(--cy-border-strong);
  color: var(--cy-ink);
}

.cy-scenario-tab.is-active {
  background: var(--cy-ink);
  color: var(--cy-bg);
  border-color: var(--cy-ink);
}

.cy-scenario-tab-num {
  font-family: var(--vp-font-family-mono);
  font-size: 11.5px;
  opacity: 0.7;
  flex-shrink: 0;
}

.cy-scenario-panel {
  padding: 28px;
}

@media (max-width: 640px) {
  .cy-scenario-panel {
    padding: 18px;
  }
}

.cy-scenario-grid {
  display: grid;
  grid-template-columns: minmax(0, 1.18fr) minmax(0, 0.92fr);
  gap: 28px;
  align-items: start;
}

.cy-scenario-grid > * {
  min-width: 0;
}

@media (max-width: 900px) {
  .cy-scenario-grid {
    grid-template-columns: minmax(0, 1fr);
    gap: 22px;
  }
}

.cy-problem-box,
.cy-solution-box {
  padding: 14px 16px;
  border-radius: 9px;
  line-height: 1.65;
  font-size: 14px;
  margin-bottom: 14px;
  overflow-wrap: break-word;
}

.cy-problem-box {
  background: var(--cy-bg-subtle);
  border-left: 3px solid var(--cy-amber);
  color: var(--cy-ink-secondary);
}

.cy-solution-box {
  background: var(--cy-emerald-soft);
  border-left: 3px solid var(--cy-emerald-bright);
  color: var(--cy-ink);
  margin-bottom: 0;
}

.cy-flow-box {
  background: var(--cy-bg-subtle);
  border: 1px solid var(--cy-border);
  border-radius: 10px;
  padding: 18px;
  min-width: 0;
}

.cy-flow-steps {
  list-style: none;
  padding: 0;
  margin: 0 0 16px;
  display: flex;
  flex-direction: column;
  gap: 10px;
}

.cy-flow-steps li {
  display: flex;
  align-items: flex-start;
  gap: 10px;
  font-size: 13px;
  font-weight: 600;
  color: var(--cy-ink);
  background: var(--cy-bg-elevated);
  border: 1px solid var(--cy-border);
  padding: 9px 12px;
  border-radius: 7px;
  line-height: 1.45;
  min-width: 0;
  overflow-wrap: break-word;
}

.cy-flow-index {
  width: 22px;
  height: 22px;
  border-radius: 50%;
  background: var(--cy-emerald-soft);
  color: var(--cy-emerald);
  font-family: var(--vp-font-family-mono);
  font-size: 11.5px;
  font-weight: 700;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}

.cy-metrics-strip {
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
}

.cy-metric-chip {
  font-size: 12px;
  font-weight: 650;
  color: var(--cy-emerald);
  background: var(--cy-emerald-soft);
  border: 1px solid var(--cy-emerald-border);
  padding: 4px 10px;
  border-radius: 999px;
  max-width: 100%;
  overflow-wrap: break-word;
}

.cy-code-tabs {
  display: flex;
  flex-wrap: wrap;
  gap: 6px;
  margin-bottom: 12px;
}

.cy-code-tab {
  padding: 8px 13px;
  border-radius: 7px;
  border: 1px solid var(--cy-border);
  background: var(--cy-bg-elevated);
  color: var(--cy-ink-secondary);
  font-family: var(--vp-font-family-mono);
  font-size: 12px;
  font-weight: 600;
  cursor: pointer;
}

.cy-code-tab.is-active {
  background: var(--cy-emerald-soft);
  color: var(--cy-emerald);
  border-color: var(--cy-emerald-border);
}

.cy-table-wrap {
  width: 100%;
  max-width: 100%;
  overflow-x: auto;
  -webkit-overflow-scrolling: touch;
  border: 1px solid var(--cy-border);
  border-radius: 12px;
  background: var(--cy-bg-elevated);
}

.cy-compare-table {
  width: 100%;
  min-width: 640px;
  border-collapse: collapse;
  font-size: 13.5px;
  text-align: left;
}

.cy-compare-table th,
.cy-compare-table td {
  padding: 13px 16px;
  border-bottom: 1px solid var(--cy-border);
  vertical-align: top;
  line-height: 1.55;
}

.cy-compare-table th {
  background: var(--cy-bg-subtle);
  font-weight: 700;
  color: var(--cy-ink);
}

.cy-compare-table tr:last-child td {
  border-bottom: none;
}

.cy-compare-table .is-cybros {
  background: var(--cy-emerald-soft);
  color: var(--cy-ink);
  font-weight: 600;
}

.cy-cta-banner {
  background: var(--cy-bg-elevated);
  border: 1px solid var(--cy-border-strong);
  border-radius: 14px;
  padding: 32px;
  display: flex;
  flex-wrap: wrap;
  justify-content: space-between;
  align-items: center;
  gap: 22px;
  box-shadow: var(--cy-shadow-md);
}

@media (max-width: 640px) {
  .cy-cta-banner {
    padding: 20px;
  }
}
</style>
