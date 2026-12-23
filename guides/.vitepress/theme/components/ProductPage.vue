<script setup lang="ts">
import { computed } from 'vue'
import MarketingShell from './MarketingShell.vue'

const props = withDefaults(defineProps<{ lang?: 'en' | 'zh' }>(), { lang: 'en' })
const isZh = computed(() => props.lang === 'zh')
const prefix = computed(() => (isZh.value ? '/zh' : ''))

const components = computed(() =>
  isZh.value
    ? [
        {
          badge: '01 · NEXUS KERNEL & GATEWAY',
          title: 'Nexus：面向个人与多成员团队的有状态内核与模型网关',
          summary:
            'Nexus 将托管式 Agent 平台最核心的状态机制沉淀为独立服务端内核：管理多成员账号与 SSO、共享/私有工作区、持久会话、DAG 任务图、长上下文剪枝压缩、五层记忆集合、静默/自动定时调度以及精细的三级成本预算账本。',
          points: [
            '多用户协作与企业 SSO：内置 OIDC / OAuth 2.0 单点登录（GitLab、Google、Entra ID、Okta、Keycloak），支持混合登录或强制仅 SSO、JIT 建号、群组准入与会话级读写/隐身（none）权限。',
            '三级预算与成本护栏：支持配置组织计费单位，管理员管理人类成员周期余额、成员管理名下 Agent 津贴、每个会话还可独立设置 cost_limit 触顶挂起与续跑。',
            '三大原语与持久事件流：Conversation（人类会话，支持双边链接与人类原地 Takeover）、Run（DAG 任务图）与 InferenceRequest（文本、生图、语音、转写、向量与决策六大工作负载，支持实时 lifecycle 订阅）。',
            '多厂商统一模型网关：同时接入 OpenAI 6.2、Claude 5、Gemini 4、Kimi K3.1、DeepSeek V4、Grok 4.7、OpenRouter、Codex OAuth 订阅与本地推理端点，切换模型自动保留思考签名与摘要。',
          ],
          link: `${prefix.value}/overview/architecture`,
          linkLabel: '了解内核架构 →',
        },
        {
          badge: '02 · RHO APPLICATION',
          title: 'rho：装好即用的 7×24 随身助理与专业编程协同伙伴',
          summary:
            'rho 是随 Cybros 默认交付的旗舰智能体应用，特别适合部署在个人服务器、NAS 或团队云主机上长期运行。它融合了全天候个人/团队助理与对标 Claude Code / Codex 的工程能力，且 100% 构建在 Nexus 公开 API 之上。',
          points: [
            '四端无缝协同：零构建依赖的现代 WebUI（支持本机免密、解锁密码或 Nexus OAuth 登录门禁，内置 Nexus 模型管理面板）、Telegram 多机器人、编辑器 ACP 服务与 CLI（支持 --until 验收循环）。',
            '预设、持久 Bot 与子智能体角色：内置 Personal 与 Peer 预设，以及 worker / planner / explorer / reviewer 子角色（支持跟随调用方实际模型 Follow the delegator）。',
            'V8 Code Mode 与 ACP 智能体委托：通过内嵌 V8 JavaScript 虚拟机单轮编排多工具调用与并行分支；还可通过 rho-acp-client 委托外部 ACP 智能体会话。',
            '工作区快照与受管扩展包：首次写文件前自动创建 SQLite 快照并生成行级差异审阅卡片；支持在不改动受保护安装目录的前提下开发与回滚本地扩展包（rho.packages）。',
          ],
          link: `${prefix.value}/use/`,
          linkLabel: '进入 rho 专章 →',
        },
        {
          badge: '03 · RUNNERS & MCP ECOSYSTEM',
          title: 'Runners、工具提供方与托管 MCP：零入站端口连接你的所有机器',
          summary:
            '无论你的 Nexus 跑在家用 NAS 还是云端 VPS，你都可以把笔记本、台式开发机或内网 GPU 服务器作为纯出站 Runner 挂载上来，代码在哪里，工具就在哪里执行。',
          points: [
            '内置或跨机器独立部署：rho 默认在同一应用连接上提供容器/本机 Local Runner；也可独立注册私有（user_private）或全团队共享（account_wide）Runner。',
            '单次运行跨多台机器：同一个 Run 可将不同工具精确路由至不同 Runner，并按机器独立记录写操作影响（RunnerEffects）与检查点回滚。',
            '五大工具来源统一治理：26 个内核工具、Runner 环境工具、工作区工具提供方池（支持覆写 nexus.memory）、Agent 自有工具，以及人类托管的 Nexus HTTP MCP 连接（原生支持 OAuth 2.1 PKCE 自动刷新）与本地 stdio MCP。',
            '交互式 WebRTC 终端：启用 rho.terminal 后可在浏览器直接打开或附着真实 PTY 终端，支持直接候选或 TURN 中继。',
          ],
          link: `${prefix.value}/runners/`,
          linkLabel: '查看 Runner 机制 →',
        },
        {
          badge: '04 · CONSOLE, CMCTL & SDKS',
          title: '中英双语管理控制台、cmctl 运维工具与三语言官方 SDK',
          summary:
            '既照顾个人与团队管理员的日常运维体验，又为二次开发者提供严丝合缝的多语言协议客户端。',
          points: [
            'Nexus Web 控制台（支持英文与简体中文切换）：管理成员邀请、SSO、模型目录、成员余额，审阅待处理审批/追问，恢复超限会话并流式导出工作区 JSONL.gz 数据包。',
            'cmctl 命令行运维：默认采用浏览器设备码登录（完美兼容企业 SSO），提供交互式向导、上游模型自动发现、连通性探测与执行明细保留期配置。',
            '三语言对等 SDK 与 OpenAPI 3.2：cybros_agent (Ruby 4.0+)、@cybros/agent (Node 22/24 零 HTTP 运行时依赖)、cybros-agent (Rust Tokio) + 实时同步的 /openapi.json。',
          ],
          link: `${prefix.value}/build/`,
          linkLabel: '探索 SDK 与开发指南 →',
        },
      ]
    : [
        {
          badge: '01 · NEXUS KERNEL & GATEWAY',
          title: 'Nexus: Stateful Agent Kernel for Solo Servers & Multi-User Teams',
          summary:
            'Nexus packages the hardest parts of managed agent infrastructure into one server kernel: multi-user accounts with SSO, private/shared workspaces, durable sessions, DAG runs, compaction, 5-scope memory, quiet/auto schedules, and three-tier budget ledgers.',
          points: [
            'Multi-User Collaboration & SSO: OIDC and OAuth 2.0 single sign-on (GitLab, Google Workspace, Entra ID, Okta, Keycloak) with mixed or SSO-only enforcement, JIT provisioning, group gating, and concealing conversation ACLs.',
            'Three-Tier Budget Governance: configure an Account cost unit once—admins manage Human balance windows, stewards set per-Agent allowances, and members set per-Conversation cost_limit guards.',
            'Three Core Primitives: Conversation (with bilateral links and Human in-place takeover), Run (durable task DAG), and InferenceRequest (text, image, speech, transcription, embedding, and decision workloads with realtime lifecycle streams).',
            'Multi-Vendor Model Gateway: OpenAI 6.2, Claude 5, Gemini 4, Kimi K3.1, DeepSeek V4, Grok 4.7, OpenRouter, Codex OAuth subscriptions, and local endpoints—preserving reasoning across switches.',
          ],
          link: '/overview/architecture',
          linkLabel: 'Explore Architecture →',
        },
        {
          badge: '02 · RHO APPLICATION',
          title: 'rho: Always-On Personal & Coding Agent Ready on Day One',
          summary:
            'rho ships with Cybros for immediate daily use on a personal server, NAS, or team VPS—combining a 24/7 assistant with Claude Code and Codex-class engineering capabilities built strictly on public Nexus APIs.',
          points: [
            'Four Native Surfaces: zero-build browser WebUI (with open, unlock-password, or Nexus OAuth gate plus a built-in Nexus provider panel), multi-bot Telegram, editor ACP server, and CLI (--until loops).',
            'Presets, Bots & Subagent Roles: ships Personal, Peer, and worker / planner / explorer / reviewer roles with Follow-the-delegator model inheritance.',
            'V8 Code Mode & ACP Agent Delegation: orchestrate multi-step tool fans in one round with embedded V8 JavaScript, or delegate external ACP sessions via rho-acp-client.',
            'SQLite Checkpoints & Managed Packages: automatic pre-write snapshots with inline Edited files diff cards, plus safe local extension packaging via rho.packages.',
          ],
          link: '/use/',
          linkLabel: 'Explore rho Section →',
        },
        {
          badge: '03 · RUNNERS & MCP ECOSYSTEM',
          title: 'Runners, Tool Providers & Managed MCP Over Outbound HTTPS',
          summary:
            'Host Nexus on a NAS or cloud VPS while attaching laptops, workstations, or GPU boxes as outbound-only Runners—executing tools right where your files live with zero inbound firewall ports.',
          points: [
            'Bundled or Standalone: rho serves its Local runner on the same connection, while standalone Runners register as user_private or account_wide.',
            'Multi-Runner Runs: route tasks across several machines in one Run and track per-Runner write effects and checkpoints independently.',
            'Five Provenance-Tracked Tool Sources: 26 kernel tools, Runner tools, Workspace tool-provider pools, Agent tools, and Human-owned HTTP MCP connections (with native OAuth 2.1 PKCE) alongside local stdio MCP.',
            'Interactive WebRTC Terminals: attach live browser PTY sessions through rho.terminal over direct UDP or TURN.',
          ],
          link: '/runners/',
          linkLabel: 'Explore Runners →',
        },
        {
          badge: '04 · CONSOLE, CMCTL & SDKS',
          title: 'Bilingual Work Console, cmctl Operator CLI & Three Official SDKs',
          summary:
            'Operate your deployment cleanly through the web console or terminal, and build custom agent software in Ruby, TypeScript, or Rust.',
          points: [
            'Nexus Web Console (English & Simplified Chinese): manage users, SSO, providers, and balances; adjudicate approvals; recover cost-capped runs; and stream gzipped JSONL workspace exports.',
            'cmctl Operator CLI: browser device-code login (SSO-ready), guided setup wizard, model discovery, connection probes, and retention controls.',
            'Official SDKs & OpenAPI 3.2: cybros_agent (Ruby 4.0+), @cybros/agent (Node 22/24, zero HTTP deps), and cybros-agent (Rust Tokio) backed by live /openapi.json.',
          ],
          link: '/build/',
          linkLabel: 'Explore SDKs & APIs →',
        },
      ],
)
</script>

<template>
  <MarketingShell :lang="lang" active="product">
    <section class="cy-section cy-grid-backdrop">
      <div class="cy-container">
        <span class="cy-eyebrow">
          <span class="cy-eyebrow-dot" />
          {{ isZh ? '产品全景与技术架构' : 'Product & Architecture' }}
        </span>
        <h1 class="cy-h1" style="max-width: 900px;">
          {{
            isZh
              ? '一套自托管平台，兼顾 Pro 个人极客的轻快与多用户团队的治理。'
              : 'Lightweight Enough for a Home NAS. Complete Enough for a Whole Team.'
          }}
        </h1>
        <p class="cy-lead">
          {{
            isZh
              ? 'Cybros 将「有状态执行、SSO 鉴权、多模型网关与预算账本」（Nexus）与「交互体验及业务策略」（rho 或自研应用）正交解耦，并通过纯出站 Runner 连接你的每一台设备。'
              : 'Cybros separates stateful execution, SSO, model routing, and budgets (Nexus) from product UX and policy (rho or your own app), connected to your machines over outbound-only Runners.'
          }}
        </p>
      </div>
    </section>

    <section class="cy-section">
      <div class="cy-container" style="display: flex; flex-direction: column; gap: 24px;">
        <article v-for="(item, idx) in components" :key="idx" class="cy-card cy-product-card">
          <div class="cy-product-item">
            <div>
              <span class="cy-badge cy-badge-emerald" style="margin-bottom: 12px;">{{ item.badge }}</span>
              <h2 style="font-size: 1.48rem; font-weight: 760; letter-spacing: -0.02em; margin: 0 0 14px; color: var(--cy-ink);">
                {{ item.title }}
              </h2>
              <p style="color: var(--cy-ink-secondary); line-height: 1.68; font-size: 14.5px; margin: 0 0 20px;">
                {{ item.summary }}
              </p>
              <a :href="item.link" class="cy-btn cy-btn-secondary">
                {{ item.linkLabel }}
              </a>
            </div>
            <ul class="cy-feature-points">
              <li v-for="(pt, pIdx) in item.points" :key="pIdx">
                <span class="cy-point-bullet">◆</span>
                <span>{{ pt }}</span>
              </li>
            </ul>
          </div>
        </article>
      </div>
    </section>

    <!-- Responsibility Split Matrix -->
    <section class="cy-section" style="background: var(--cy-bg-subtle); border-bottom: none;">
      <div class="cy-container">
        <h2 class="cy-h2" style="margin-top: 0;">
          {{ isZh ? '清晰的职责边界：Nexus 管机制，Agent 管策略' : 'Deliberate Division of Ownership' }}
        </h2>
        <p class="cy-lead" style="margin-bottom: 26px;">
          {{
            isZh
              ? '多个不同策略的智能体应用可以同时运行在同一个 Nexus 实例上，共享统一的成员 SSO、工作区权限、模型目录与预算护栏。'
              : 'Multiple agent applications with different personas, routing policies, and UIs can share one Nexus deployment, its SSO, workspaces, and model gateway.'
          }}
        </p>

        <div class="cy-product-table-wrap">
          <table class="cy-product-table">
            <thead>
              <tr>
                <th>{{ isZh ? '领域' : 'Layer' }}</th>
                <th>{{ isZh ? 'Nexus 内核负责（通用机制）' : 'Nexus Owns (Kernel Mechanisms)' }}</th>
                <th>{{ isZh ? 'rho 或自研 Agent 负责（产品策略）' : 'rho / Your Agent Owns (Product Policy)' }}</th>
              </tr>
            </thead>
            <tbody>
              <tr>
                <td><strong>{{ isZh ? '账号、SSO 与状态' : 'Identity & State' }}</strong></td>
                <td>{{ isZh ? '多成员账号、OIDC/OAuth2 SSO、工作区、会话分支、DAG 任务、五层记忆集合、定时调度与上传产物' : 'Users, OIDC/OAuth2 SSO, workspaces, conversations, DAG tasks, 5-scope memory, schedules, uploads' }}</td>
                <td>{{ isZh ? '本地设置文件、凭据保险箱、已安装插件及扩展包状态' : 'Local settings.json, credential vaults, installed plugins, and UI preferences' }}</td>
              </tr>
              <tr>
                <td><strong>{{ isZh ? '执行循环与压缩' : 'Loop & Compaction' }}</strong></td>
                <td>{{ isZh ? '提示词槽位组装、模型轮次推进、缓存前缀对齐、优先剪枝与摘要压缩、有序模型回退' : 'Prompt assembly, model rounds, cache-prefix stability, pruning/compaction, ordered fallback' }}</td>
                <td>{{ isZh ? '系统提示词含义、角色预设、默认模型选择、Code Mode 与子角色委托策略' : 'System prompt meaning, presets, model choice, Code Mode & subagent delegation policy' }}</td>
              </tr>
              <tr>
                <td><strong>{{ isZh ? '工具、MCP 与审批' : 'Tools, MCP & Safety' }}</strong></td>
                <td>{{ isZh ? '异步收件箱、旋转 Claim-Token、托管 HTTP MCP OAuth 调用、Glob 审批规则求值与挂起' : 'Executor inbox, rotated Claim-Tokens, managed HTTP MCP OAuth, opaque glob rule evaluation' }}</td>
                <td>{{ isZh ? '本机文件/Shell/浏览器/本地 MCP 实现，以及定义何种操作需拦截或询问的规则' : 'Concrete bash/file/browser/local-MCP tools and authored approval rules' }}</td>
              </tr>
              <tr>
                <td><strong>{{ isZh ? '预算与管理触点' : 'Budgets & Surfaces' }}</strong></td>
                <td>{{ isZh ? '成员周期余额、Agent 津贴、单会话 cost_limit、7 日聚合统计与中英双语管理台' : 'Human balances, Agent allowances, Conversation cost_limit, 7-day analytics & admin console' }}</td>
                <td>{{ isZh ? '对话 WebUI、Telegram 群组/Topic 路由、编辑器 ACP 与终端交互体验' : 'Chat WebUI, Telegram routing & debounce, editor ACP server, and CLI UX' }}</td>
              </tr>
            </tbody>
          </table>
        </div>
      </div>
    </section>
  </MarketingShell>
</template>

<style scoped>
.cy-product-card {
  padding: 28px;
}

@media (max-width: 640px) {
  .cy-product-card {
    padding: 18px;
  }
}

.cy-product-item {
  display: grid;
  grid-template-columns: minmax(0, 0.95fr) minmax(0, 1.15fr);
  gap: 32px;
  align-items: start;
}

.cy-product-item > * {
  min-width: 0;
}

@media (max-width: 900px) {
  .cy-product-item {
    grid-template-columns: minmax(0, 1fr);
    gap: 22px;
  }
}

.cy-feature-points {
  list-style: none;
  padding: 0;
  margin: 0;
  display: flex;
  flex-direction: column;
  gap: 12px;
}

.cy-feature-points li {
  display: flex;
  gap: 12px;
  align-items: flex-start;
  padding: 13px 15px;
  border-radius: 9px;
  background: var(--cy-bg-subtle);
  border: 1px solid var(--cy-border);
  font-size: 13.8px;
  line-height: 1.62;
  color: var(--cy-ink);
  min-width: 0;
  overflow-wrap: break-word;
}

.cy-point-bullet {
  color: var(--cy-emerald);
  font-size: 11px;
  margin-top: 4px;
  flex-shrink: 0;
}

.cy-product-table-wrap {
  width: 100%;
  max-width: 100%;
  overflow-x: auto;
  -webkit-overflow-scrolling: touch;
  border: 1px solid var(--cy-border);
  border-radius: 12px;
  background: var(--cy-bg-elevated);
}

.cy-product-table {
  width: 100%;
  min-width: 620px;
  border-collapse: collapse;
  font-size: 13.8px;
  text-align: left;
}

.cy-product-table th,
.cy-product-table td {
  padding: 14px 16px;
  border-bottom: 1px solid var(--cy-border);
  line-height: 1.6;
  vertical-align: top;
}

.cy-product-table th {
  background: var(--cy-bg-subtle);
  font-weight: 700;
  color: var(--cy-ink);
}

.cy-product-table tr:last-child td {
  border-bottom: none;
}
</style>
