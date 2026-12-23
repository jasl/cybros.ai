<script setup lang="ts">
import { computed } from 'vue'
import MarketingShell from './MarketingShell.vue'

const props = withDefaults(defineProps<{ lang?: 'en' | 'zh' }>(), { lang: 'en' })
const isZh = computed(() => props.lang === 'zh')
const prefix = computed(() => (isZh.value ? '/zh' : ''))

const blueprints = computed(() =>
  isZh.value
    ? [
        {
          category: '场景一 · Pro 个人极客（家用服务器 / NAS / 个人云 VPS）',
          title: '装在 NAS、Mac mini 或云 VPS 上的 24 小时随身编程与个人中枢',
          audience: '核心收益：笔记本休眠不断联、多端无缝接续、集中纳管个人订阅与 API Key',
          whyHard:
            '单机终端工具（如仅跑在笔记本上的 CLI Agent）合盖即停，出门在外手机无法接续；而把所有日常工作流搬上单一云厂商托管沙箱，不仅无法直接读写家里机器上的项目，也无法混用你手头的多个模型订阅与本地显卡。',
          howItWorks:
            '用单行脚本或 Dokploy 将 Nexus + rho 部署在你的 Linux 家用机、支持 Docker Compose 的 NAS（如群晖、TrueNAS、Unraid、飞牛等，通过 --dir 指定持久化卷）或个人云 VPS 上。在内置 Nexus 面板一次性配好 Claude、OpenAI、Gemini、Kimi、OpenRouter、Codex 订阅与本地 Ollama/vLLM；把随身笔记本或台式机装上宿主机版 rho / Runner，通过纯出站 HTTPS 连回你的中心节点，随时在浏览器、Telegram 或编辑器（ACP）里无缝切换工作。',
          primitives: ['Docker Stack (--dir 持久卷)', 'Dokploy HTTPS 部署', 'Codex 订阅 + 多模型网关', '跨机器纯出站 Runner'],
          startLink: `${prefix.value}/operate/deployment-layouts`,
          startText: '查看个人服务器 / NAS / Dokploy 部署指南 →',
        },
        {
          category: '场景二 · 技术与创业团队（多用户协作 · 企业 SSO · 预算管理）',
          title: '一套私有化平台服务全团队：统一 SSO 登录、共享工作区与三级预算防线',
          audience: '核心收益：替代零散个人订阅、账号离职即切、账单上限精细可控且保护成员隐私',
          whyHard:
            '5 到 100 人的研发或产品团队往往苦于：员工各自报销不同工具、散落 API Key 无法审计；如果共用一个总 Key，又没法限制单人或单个实验失控烧钱；而公有云企业版按席位收费高昂且代码出域。',
          howItWorks:
            '部署一套团队共享的 Cybros 实例，接入团队现有的 GitLab、Google Workspace、Microsoft Entra ID、Okta 或自建 Keycloak 单点登录（支持强制 SSO-only、首次登录自动建号 JIT 与群组校验）。按项目建立全员共享工作区（Account-Wide）或个人私有工作区（Private），敏感对话可设为 none 完全隐身。管理员为每位成员开启月度/周期余额窗口，成员为名下 Agent 设置津贴，具体任务还可设单会话 cost_limit——超限安全挂起，调高后原地重试不丢进度。',
          primitives: ['OIDC / OAuth 2.0 SSO + JIT', 'Private & Account-Wide Workspaces', '成员余额 + Agent 津贴 + 会话限额', '隐私友好的全局统计'],
          startLink: `${prefix.value}/operate/enterprise-sign-in`,
          startText: '查看团队 SSO 与多用户预算指南 →',
        },
        {
          category: '场景三 · 7×24 自动化值守与跨渠道群机器人',
          title: '静默定时巡检（异常才报警）与安全隔离的 Telegram 团队群助手',
          audience: '核心收益：消除定时刷屏噪音、群聊不泄漏宿主机权限、随时人工接管现场',
          whyHard:
            '传统定时任务缺乏推理能力，普通定时 Agent 又会在每次正常检查时往群里发一堆废话；而把具备本地文件/Shell 权限的 Agent 放进多人聊天群，极易造成越权隐患与上下文串台。',
          howItWorks:
            '对周期巡检配置 wake: "passive"（静默唤醒）：Agent 在后台子会话检查仓库、监控或人类托管的 HTTP MCP 服务，正常时静默归档，异常时动态调用 set_result_wake("auto") 提醒值班人，人工可一键 Takeover 接管该子会话继续排障。对 Telegram 多人协作，创建目标绑定到具体群组/Topic 的外部模式 Bot——系统自动剥离本机 Shell 工具与主人私密记忆，按每位发言人（Speaker）独立维护记忆并执行严格的审批规则。',
          primitives: ['Schedules (wake: passive -> auto)', 'Target-Bound Telegram Bots', '按 Speaker 记忆隔离', 'Human Conversation Takeover'],
          startLink: `${prefix.value}/use/telegram`,
          startText: '查看 Telegram 多机器人与定时任务指南 →',
        },
        {
          category: '场景四 · 开发者与自研产品集成（SDK 内嵌内核）',
          title: '把 Nexus 作为你自研软件的托管 Agent 后端，省去数月基础设施造轮子',
          audience: '核心收益：开箱获得持久 DAG、自动压缩、缓存对齐、MCP OAuth 与多模型容灾',
          whyHard:
            '在自有业务软件里从零基于裸模型 API 搭建可靠的多步 Agent，需要耗费大量精力解决状态持久化、长对话爆窗口剪枝、Prompt Cache 前缀防失效、并发锁、工具超时重放与用量分析。',
          howItWorks:
            '直接使用官方 TypeScript（@cybros/agent）、Ruby（cybros_agent）或 Rust（cybros-agent）SDK 连接 Nexus。你的代码只需专注于业务提示词、前端交互与自定义工具提供方；Nexus 提供完整的有状态会话、任务级代码编排（Task Operations）、直接多模态模型调用（InferenceRequest 含实时 lifecycle 流）以及自动校验同步的 OpenAPI 3.2 契约。',
          primitives: ['TypeScript / Ruby / Rust SDKs', 'Task-Scoped Operations', 'InferenceRequest (6 Workloads)', 'OpenAPI 3.2'],
          startLink: `${prefix.value}/build/`,
          startText: '进入自定义 Agent 开发指南 →',
        },
      ]
    : [
        {
          category: 'Scenario 01 · Pro Solo Users (Home Server / NAS / Cloud VPS)',
          title: 'Your Always-On Personal & Coding Hub on a Home Server, NAS, or VPS',
          audience: 'Key Win: Runs 24/7 while your laptop sleeps, unifies all your keys & subscriptions',
          whyHard:
            'Terminal-only coding CLIs stop when your laptop closes and cannot be steered from your phone, while vendor cloud sandboxes cannot touch projects on your home machines or mix subscriptions with local GPUs.',
          howItWorks:
            'Install Nexus + rho on a Mac mini, Linux mini-PC, Docker-capable NAS (--dir on your persistent volume), or a Dokploy cloud VPS. Configure Claude 5, GPT-6.2, Gemini 4, Kimi, OpenRouter, Codex OAuth subscriptions, and local vLLM/Ollama in rho’s built-in Nexus panel. Attach your daily laptop or desktop as an outbound-only Runner and work seamlessly across WebUI, Telegram, Editor ACP, and CLI.',
          primitives: ['Docker Stack (--dir Volume)', 'Dokploy HTTPS Recipe', 'Codex OAuth + Multi-Model Gateway', 'Outbound Workstation Runners'],
          startLink: '/operate/deployment-layouts',
          startText: 'Personal Server, NAS & Dokploy Layouts →',
        },
        {
          category: 'Scenario 02 · Engineering & Product Teams (Multi-User · SSO · Budgets)',
          title: 'One Self-Hosted Platform for Your Team—With SSO & Three-Tier Budgets',
          audience: 'Key Win: Replace scattered keys, enforce SSO, cap runaway spend without snooping',
          whyHard:
            'Sharing raw API keys across a team leaves zero auditability and lets one runaway loop burn through monthly budgets, while per-seat cloud platforms are costly and hold your repositories externally.',
          howItWorks:
            'Connect GitLab, Google Workspace, Entra ID, Okta, or Keycloak via OIDC / OAuth 2.0 SSO (supporting SSO-only mode, JIT provisioning, group checks, and cmctl device login). Organize work in Private or Account-Wide Workspaces with concealing conversation ACLs. Admins open windowed balances per Human, stewards set per-Agent allowances, and members set per-Conversation cost_limit guards that pause cleanly for retry.',
          primitives: ['OIDC / OAuth 2.0 SSO + JIT', 'Private & Account-Wide Workspaces', 'Human Balances + Agent Allowances + Caps', 'Privacy-Preserving Analytics'],
          startLink: '/operate/enterprise-sign-in',
          startText: 'Team SSO & Budget Governance →',
        },
        {
          category: 'Scenario 03 · 24/7 Quiet Patrols & Multi-User Telegram Bots',
          title: 'Quiet Scheduled Monitoring & Safe Group-Topic Chat Bots',
          audience: 'Key Win: Zero routine alert spam, strict Speaker isolation, instant human takeover',
          whyHard:
            'Naive scheduled agents flood channels when everything is healthy, and wiring a personal coding agent into a group chat risks exposing local shell commands and leaking private notes.',
          howItWorks:
            'Run recurring Schedules with wake: "passive": healthy checks file silent receipts, while real incidents call set_result_wake("auto") to alert your main conversation or Telegram, where a human can take over the child conversation in place. For group chats, bind dedicated external-audience Bots in rho that strip host shell access, isolate Speaker memory per participant, and use curated HTTP MCP OAuth tools.',
          primitives: ['Schedules (wake: passive -> auto)', 'Target-Bound Telegram Bots', 'Per-Speaker Memory Isolation', 'Human Conversation Takeover'],
          startLink: '/use/telegram',
          startText: 'Telegram Bots & Scheduled Jobs →',
        },
        {
          category: 'Scenario 04 · Application Builders (Multi-Language SDKs)',
          title: 'Embed Nexus as the Stateful Agent Backend Inside Your Own Software',
          audience: 'Key Win: Skip months of building turn schemas, compaction, approvals, and replay',
          whyHard:
            'Building production agents from scratch on raw LLM APIs forces you to invent Postgres persistence, context pruning, cache-prefix alignment, approval state machines, and usage ledgers.',
          howItWorks:
            'Connect with official TypeScript (@cybros/agent), Ruby (cybros_agent), or Rust (cybros-agent) SDKs. Your app owns domain prompts, UI, and custom tool providers; Nexus supplies durable DAG runs, task-scoped code operations, direct multimodal InferenceRequests (with realtime lifecycle streams), and verified OpenAPI 3.2 contracts.',
          primitives: ['TypeScript / Ruby / Rust SDKs', 'Task-Scoped Operations', 'InferenceRequest (6 Workloads)', 'OpenAPI 3.2'],
          startLink: '/build/',
          startText: 'Build Custom Agents Guide →',
        },
      ],
)
</script>

<template>
  <MarketingShell :lang="lang" active="use-cases">
    <section class="cy-section cy-grid-backdrop">
      <div class="cy-container">
        <span class="cy-eyebrow">
          <span class="cy-eyebrow-dot" />
          {{ isZh ? 'PRO 个人与团队落地场景' : 'Pro Individual & Team Use Cases' }}
        </span>
        <h1 class="cy-h1" style="max-width: 920px;">
          {{
            isZh
              ? '无论是个人 NAS/云服务器玩家，还是多成员协作团队，都能找到清晰用法。'
              : 'Clear Workflows for Solo Self-Hosters, Teams, and Builders.'
          }}
        </h1>
        <p class="cy-lead">
          {{
            isZh
              ? 'Cybros 不是抽象的底层概念拼盘——从 5 分钟搭好个人 24 小时 AI 工作台，到为整个团队接好 SSO 单点登录与预算配额，以下是四个最核心的真实使用方式。'
              : 'From a 5-minute solo server or NAS setup to a multi-user team installation with SSO and budget ledgers, here is how Cybros fits day-to-day work.'
          }}
        </p>
      </div>
    </section>

    <section class="cy-section">
      <div class="cy-container" style="display: flex; flex-direction: column; gap: 24px;">
        <article v-for="(bp, idx) in blueprints" :key="idx" class="cy-card cy-bp-card">
          <div style="display: flex; flex-wrap: wrap; justify-content: space-between; gap: 10px; margin-bottom: 12px;">
            <span class="cy-badge cy-badge-emerald">{{ bp.category }}</span>
            <span style="font-size: 13px; color: var(--cy-ink-muted); font-weight: 600;">{{ bp.audience }}</span>
          </div>

          <h2 style="font-size: 1.45rem; font-weight: 760; letter-spacing: -0.02em; margin: 0 0 18px; color: var(--cy-ink);">
            {{ bp.title }}
          </h2>

          <div class="cy-bp-columns">
            <div class="cy-bp-col cy-bp-risk">
              <h3>{{ isZh ? '传统方案痛点' : 'Why Existing Options Fall Short' }}</h3>
              <p>{{ bp.whyHard }}</p>
            </div>
            <div class="cy-bp-col cy-bp-how">
              <h3>{{ isZh ? 'Cybros 落地方案' : 'How Cybros Solves It' }}</h3>
              <p>{{ bp.howItWorks }}</p>
            </div>
          </div>

          <div style="display: flex; flex-wrap: wrap; justify-content: space-between; align-items: center; gap: 14px; margin-top: 20px; padding-top: 16px; border-top: 1px solid var(--cy-border);">
            <div style="display: flex; flex-wrap: wrap; gap: 8px;">
              <span v-for="(p, pIdx) in bp.primitives" :key="pIdx" class="cy-badge">{{ p }}</span>
            </div>
            <a :href="bp.startLink" style="color: var(--cy-emerald); font-weight: 700; font-size: 14px; text-decoration: none;">
              {{ bp.startText }}
            </a>
          </div>
        </article>
      </div>
    </section>

    <!-- Decision Guide -->
    <section class="cy-section" style="background: var(--cy-bg-subtle); border-bottom: none;">
      <div class="cy-container">
        <h2 class="cy-h2" style="margin-top: 0;">
          {{ isZh ? '三类用户的最快起步路线' : 'Pick Your Fastest Path' }}
        </h2>
        <div class="cy-decision-grid">
          <div class="cy-card">
            <h3 class="cy-h3">{{ isZh ? '路线 A：Pro 个人用户（NAS / 个人服务器 / VPS）' : 'Path A: Pro Individual (NAS / Home Server / VPS)' }}</h3>
            <p style="color: var(--cy-ink-secondary); font-size: 14px; line-height: 1.65;">
              {{
                isZh
                  ? '运行一键安装脚本或使用 Dokploy 模板，配好模型后直接在 WebUI、Telegram、编辑器 ACP 与终端里使用 rho。'
                  : 'Run the one-line Docker installer or Dokploy recipe, add your providers in rho’s Nexus panel, and start working across Web, Telegram, and ACP.'
              }}
            </p>
            <a :href="`${prefix}/get-started/install`" class="cy-btn cy-btn-emerald" style="margin-top: 8px;">
              {{ isZh ? '5 分钟安装套件' : 'Install Default Stack' }}
            </a>
          </div>

          <div class="cy-card">
            <h3 class="cy-h3">{{ isZh ? '路线 B：多用户团队（SSO · 共享工作区 · 预算）' : 'Path B: Multi-User Team (SSO · Workspaces · Budgets)' }}</h3>
            <p style="color: var(--cy-ink-secondary); font-size: 14px; line-height: 1.65;">
              {{
                isZh
                  ? '部署在团队服务器上，配置 OIDC/OAuth 2.0 企业单点登录、邀请成员、设置成员周期余额与共享 Runner。'
                  : 'Deploy behind HTTPS, connect OIDC/OAuth 2.0 SSO, invite teammates, open member budget windows, and share account-wide workspaces.'
              }}
            </p>
            <a :href="`${prefix}/enterprise`" class="cy-btn cy-btn-primary" style="margin-top: 8px;">
              {{ isZh ? '查看团队部署与治理' : 'Team SSO & Budgets' }}
            </a>
          </div>

          <div class="cy-card">
            <h3 class="cy-h3">{{ isZh ? '路线 C：应用开发者（Ruby / TS / Rust SDK）' : 'Path C: Application Developer (SDKs & API)' }}</h3>
            <p style="color: var(--cy-ink-secondary); font-size: 14px; line-height: 1.65;">
              {{
                isZh
                  ? '基于 Agent API v1 与官方三语言 SDK 构建你自己的产品前端、自动化流水线或专属工具提供方。'
                  : 'Build custom vertical agents, workflows, and tool providers against Nexus using TypeScript, Ruby, Rust, or OpenAPI 3.2.'
              }}
            </p>
            <a :href="`${prefix}/build/`" class="cy-btn cy-btn-secondary" style="margin-top: 8px;">
              {{ isZh ? '阅读 SDK 构建指南' : 'Build with SDKs' }}
            </a>
          </div>
        </div>
      </div>
    </section>
  </MarketingShell>
</template>

<style scoped>
.cy-bp-card {
  padding: 28px;
}

@media (max-width: 640px) {
  .cy-bp-card {
    padding: 18px;
  }
}

.cy-bp-columns {
  display: grid;
  grid-template-columns: minmax(0, 1fr) minmax(0, 1.15fr);
  gap: 18px;
}

.cy-bp-columns > * {
  min-width: 0;
}

@media (max-width: 820px) {
  .cy-bp-columns {
    grid-template-columns: minmax(0, 1fr);
  }
}

.cy-bp-col {
  padding: 16px 18px;
  border-radius: 10px;
  border: 1px solid var(--cy-border);
  min-width: 0;
  overflow-wrap: break-word;
}

.cy-bp-col h3 {
  font-size: 13.5px;
  font-weight: 700;
  margin: 0 0 8px;
  color: var(--cy-ink);
}

.cy-bp-col p {
  margin: 0;
  font-size: 14px;
  line-height: 1.68;
  color: var(--cy-ink-secondary);
}

.cy-bp-risk {
  background: var(--cy-bg-subtle);
}

.cy-bp-how {
  background: var(--cy-emerald-soft);
  border-color: var(--cy-emerald-border);
}

.cy-bp-how p {
  color: var(--cy-ink);
}

.cy-decision-grid {
  display: grid;
  grid-template-columns: repeat(3, minmax(0, 1fr));
  gap: 18px;
  margin-top: 22px;
}

.cy-decision-grid > * {
  min-width: 0;
}

@media (max-width: 920px) {
  .cy-decision-grid {
    grid-template-columns: minmax(0, 1fr);
  }
}
</style>
