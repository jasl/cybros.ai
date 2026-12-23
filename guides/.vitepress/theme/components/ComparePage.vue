<script setup lang="ts">
import { computed, ref } from 'vue'
import MarketingShell from './MarketingShell.vue'

const props = withDefaults(defineProps<{ lang?: 'en' | 'zh' }>(), { lang: 'en' })
const isZh = computed(() => props.lang === 'zh')
const tab = ref<'hosted' | 'diy' | 'cli'>('hosted')

const conceptMap = computed(() =>
  isZh.value
    ? [
        {
          hosted: 'Agent（模型、提示词、工具、MCP、技能；带版本号）',
          cybros: 'Agent Configuration 或应用层可复用 Agent Preset',
          notes: '配置与身份分离：Cybros 的 Agent 是账户内的持久成员身份，每次输入受理或轮次物化时自动冻结当次执行配置快照。',
        },
        {
          hosted: 'Environment（厂商云端沙箱或自托管沙箱）',
          cybros: 'Runner（部署在你的 NAS、开发机、服务器或容器上）',
          notes: '无云端黑盒沙箱。Runner 通过纯出站 HTTPS 轮询收件箱并宣告环境元数据，单个 Run 可跨多台 Runner 执行并分别记录回滚点。',
        },
        {
          hosted: 'Session（单一有状态会话对象）',
          cybros: 'Conversation（对话时间线） + Run（有向无环执行图）',
          notes: '将面向人的对话记录与面向机器的任务图解耦；Platform API 中的 Session 专指人类登录会话凭据。',
        },
        {
          hosted: 'Events（SSE 事件流）',
          cybros: 'Inputs、Turns、Variants 与四类持久/实时流（events / lifecycle / transcript / progress）',
          notes: 'HTTP 游标重放是唯一事实来源，Action Cable WebSocket 提供低延迟推送提示，断线重连零丢包。',
        },
        {
          hosted: 'Steer / Interrupt（中途干预或打断）',
          cybros: 'delivery_mode: steer / steer_now 以及 Stop',
          notes: 'steer_now 可在待决工具前插入新模型边界而不粗暴取消已派发工具任务，最终在同一轮汇合消费。',
        },
        {
          hosted: 'Permission Policy（按工具集设置 allow / ask / auto）',
          cybros: 'Approval Mode (bypass / ask / rules) + Glob 审批规则',
          notes: '规则基于不透明 JSON 路径与锚定通配符（deny > ask > allow），内核无需理解具体工具业务语义即可强制拦截。',
        },
        {
          hosted: 'Scheduled Deployments（定时运行）',
          cybros: 'Schedules（once / interval / daily，支持静默 wake: passive）',
          notes: '每次触发在独立子会话运行并冻结创建时的安全策略；支持正常时静默归档、异常时调用 set_result_wake("auto") 唤醒通知。',
        },
        {
          hosted: 'Subagents & Programmatic Tool Calling（多智能体与代码编排）',
          cybros: '26 个内核工具（delegate_task、spawn、request、send、links、wait…）+ 任务级操作与 V8 code 工具',
          notes: '支持多层嵌套委托、跨会话双边通信链接（ConversationLink）、人类原地接管（Takeover）与内嵌 V8 代码编排。',
        },
        {
          hosted: '账号体系与预算控制（Team Auth & Session Budgets）',
          cybros: 'OIDC / OAuth 2.0 企业 SSO + 人类成员余额 + Agent 津贴 + 单会话 cost_limit',
          notes: '支持团队统一 SSO 登录；单会话触达成本上限时安全挂起（conversation_cost_limit_reached），调高限额后直接重试原任务。',
        },
        {
          hosted: 'Multi-language SDKs',
          cybros: '官方提供 Ruby、TypeScript 与 Rust 三套 SDK + OpenAPI 3.2',
          notes: '三套 SDK 严格共享平台、成员、执行器三权凭据边界与一致的持久重放语义。',
        },
      ]
    : [
        {
          hosted: 'Agent (model, system prompt, tools, MCP, skills; versioned)',
          cybros: 'Agent configuration or an application’s reusable Agent Preset',
          notes: 'Identity and configuration are separate: an Agent is a durable Account member; each accepted input or turn freezes its exact configuration snapshot.',
        },
        {
          hosted: 'Environment (vendor cloud sandbox or self-hosted worker)',
          cybros: 'Runner (always on your NAS, workstation, server, or container)',
          notes: 'No vendor cloud sandbox. Runners poll over outbound HTTPS and announce environment metadata; one Run can target multiple Runners and track effects per Runner.',
        },
        {
          hosted: 'Session (single stateful session object)',
          cybros: 'Conversation (human timeline) + Run (durable task DAG)',
          notes: 'Separates the person’s conversation history from the execution engine. Platform API Session refers strictly to a Human login credential.',
        },
        {
          hosted: 'Events (SSE event stream)',
          cybros: 'Inputs, Turns, Variants + durable HTTP replay & Cable feeds (events, lifecycle, transcript, progress)',
          notes: 'HTTP cursor replay is authoritative; Action Cable WebSockets provide low-latency hints so disconnects lose nothing.',
        },
        {
          hosted: 'Steer or Interrupt',
          cybros: 'delivery_mode: steer or steer_now; Stop',
          notes: 'steer_now inserts an earlier model boundary ahead of pending tool calls without canceling their in-flight claims.',
        },
        {
          hosted: 'Permission policy per toolset (always_allow, always_ask, auto)',
          cybros: 'Approval mode (bypass, ask, rules) + glob approval rules',
          notes: 'Ordered deny > ask > allow globs over opaque JSON input paths; the kernel enforces rules without hardcoding tool semantics.',
        },
        {
          hosted: 'Scheduled deployments',
          cybros: 'Schedules (once, interval, daily) with passive/auto wake',
          notes: 'Runs in child conversations with frozen policy; supports quiet monitoring (wake: "passive") and runtime escalation via set_result_wake("auto").',
        },
        {
          hosted: 'Subagents, multi-agent & programmatic tool calling',
          cybros: '26 kernel tools (delegate_task, spawn, request, send, links, wait…) + task operations & V8 code tool',
          notes: 'Supports nested delegation, bilateral ConversationLinks, Human in-place takeover, authored DAG steps, and embedded V8 orchestration.',
        },
        {
          hosted: 'Team auth & session budgets',
          cybros: 'OIDC / OAuth 2.0 SSO + Human balances + Agent allowances + Conversation cost_limit',
          notes: 'Full team SSO plus soft admission caps that hold cleanly (conversation_cost_limit_reached) so you can raise the cap and retry without replaying tools.',
        },
        {
          hosted: 'Multi-language SDKs',
          cybros: 'Ruby, TypeScript, and Rust SDKs + OpenAPI 3.2',
          notes: 'All three SDKs share identical Member, Executor, and Platform credential planes and durable feed semantics.',
        },
      ],
)
</script>

<template>
  <MarketingShell :lang="lang" active="compare">
    <section class="cy-section cy-grid-backdrop">
      <div class="cy-container">
        <span class="cy-eyebrow">
          <span class="cy-eyebrow-dot" />
          {{ isZh ? '架构选型与同类产品对比' : 'Platform Comparisons & Architecture Trade-offs' }}
        </span>
        <h1 class="cy-h1" style="max-width: 920px;">
          {{
            isZh
              ? 'Cybros 与公有云托管 Agent、自研框架及单机 CLI 有何区别？'
              : 'How Cybros Compares Across the Agent Landscape.'
          }}
        </h1>
        <p class="cy-lead">
          {{
            isZh
              ? '我们将偏重选型的产品对比集中在此，保持技术使用手册的精炼。点击下方标签切换对比视角。'
              : 'Honest architectural comparisons against Claude Managed Agents, the OpenAI Agents API, in-process DIY frameworks, and standalone local coding CLIs.'
          }}
        </p>

        <div class="cy-compare-tabs" style="margin-top: 26px;">
          <button type="button" class="cy-compare-tab" :class="{ 'is-active': tab === 'hosted' }" @click="tab = 'hosted'">
            {{ isZh ? '对比：Claude Managed Agents & OpenAI Agents API' : 'vs. Claude Managed Agents & OpenAI Agents API' }}
          </button>
          <button type="button" class="cy-compare-tab" :class="{ 'is-active': tab === 'diy' }" @click="tab = 'diy'">
            {{ isZh ? '对比：LangGraph / 进程内自研框架' : 'vs. DIY Frameworks (LangGraph / Raw SDKs)' }}
          </button>
          <button type="button" class="cy-compare-tab" :class="{ 'is-active': tab === 'cli' }" @click="tab = 'cli'">
            {{ isZh ? '对比：单机 Coding CLI（Claude Code / Codex CLI）' : 'vs. Standalone Coding CLIs' }}
          </button>
        </div>
      </div>
    </section>

    <!-- TAB 1: HOSTED MANAGED AGENTS -->
    <section v-if="tab === 'hosted'" class="cy-section" style="border-bottom: none;">
      <div class="cy-container">
        <div class="cy-three-cards" style="margin-bottom: 36px;">
          <div class="cy-card">
            <h3 class="cy-h3">{{ isZh ? '1. 跑在你的 NAS / VPS / 团队服务器上' : '1. Runs on Your NAS, VPS, or Team Host' }}</h3>
            <p style="color: var(--cy-ink-secondary); font-size: 14px; line-height: 1.65; margin: 0;">
              {{
                isZh
                  ? '公有云有状态会话将对话与沙箱文件保存在厂商云端（通常不适用零数据留存 ZDR）。Cybros 把整套循环与 PostgreSQL 放在你自己的机器上，代码、记忆、SSO 绑定与账单 100% 自主掌控。'
                  : 'Vendor-hosted stateful sessions store transcripts and sandbox files in vendor clouds (often ineligible for ZDR). Cybros runs the entire harness and PostgreSQL on your own hardware.'
              }}
            </p>
          </div>
          <div class="cy-card">
            <h3 class="cy-h3">{{ isZh ? '2. 多厂商模型网关与推理签名接续' : '2. Multi-Vendor Gateway, Not Vendor Lock-In' }}</h3>
            <p style="color: var(--cy-ink-secondary); font-size: 14px; line-height: 1.65; margin: 0;">
              {{
                isZh
                  ? 'Claude 托管平台只能跑 Claude，OpenAI 只能跑 OpenAI。Nexus 同时接入 OpenAI 6.2、Claude 5、Gemini 4、Kimi K3.1、DeepSeek V4、Grok 4.7、OpenRouter、Codex 订阅与本地开源模型，并在切换模型时保留思考上下文。'
                  : 'Claude Managed Agents runs only Claude; OpenAI Agents API runs only OpenAI. Nexus unifies 10+ cloud, subscription, and local providers while preserving reasoning across switches.'
              }}
            </p>
          </div>
          <div class="cy-card">
            <h3 class="cy-h3">{{ isZh ? '3. 开箱自带 rho + 团队 SSO 与预算账本' : '3. Ships rho + Team SSO & Budget Ledgers' }}</h3>
            <p style="color: var(--cy-ink-secondary); font-size: 14px; line-height: 1.65; margin: 0;">
              {{
                isZh
                  ? '公有云 API 仍需你自行开发界面与权限系统；Cybros 安装即送完整的 rho（WebUI、Telegram、ACP、CLI），并内置多成员工作区、OIDC/OAuth2 SSO 与三级预算控制。'
                  : 'Cloud APIs still require you to build UIs, bots, and team RBAC; Cybros ships rho out of the box alongside OIDC/OAuth 2.0 SSO, shared workspaces, and 3-tier cost caps.'
              }}
            </p>
          </div>
        </div>

        <h2 class="cy-h2">{{ isZh ? '概念与原语完整映射表' : 'Concept-by-Concept Vocabulary Map' }}</h2>
        <div class="cy-map-wrap">
          <table class="cy-map-table">
            <thead>
              <tr>
                <th>{{ isZh ? '公有云托管平台概念' : 'Hosted Platforms (Claude / OpenAI)' }}</th>
                <th>Cybros</th>
                <th>{{ isZh ? '架构差异说明' : 'Architectural Notes' }}</th>
              </tr>
            </thead>
            <tbody>
              <tr v-for="(row, rIdx) in conceptMap" :key="rIdx">
                <td><strong>{{ row.hosted }}</strong></td>
                <td style="color: var(--cy-emerald); font-weight: 650;">{{ row.cybros }}</td>
                <td>{{ row.notes }}</td>
              </tr>
            </tbody>
          </table>
        </div>
      </div>
    </section>

    <!-- TAB 2: DIY FRAMEWORKS -->
    <section v-if="tab === 'diy'" class="cy-section" style="border-bottom: none;">
      <div class="cy-container">
        <h2 class="cy-h2" style="margin-top: 0;">
          {{ isZh ? '进程内开发库（Library） vs. 有状态执行内核（Kernel）' : 'In-Process Agent Library vs. Stateful Agent Kernel' }}
        </h2>
        <p class="cy-lead" style="margin-bottom: 26px;">
          {{
            isZh
              ? 'LangGraph、Vercel AI SDK 或 OpenAI Agents SDK 是优秀的进程内控制流库，但如果你要做一个支持多成员登录、长任务恢复、预算控制与跨机器工具调度的完整系统，Nexus 能替你省下数月底层开发：'
              : 'Libraries like LangGraph, Vercel AI SDK, or OpenAI Agents SDK handle in-process control flow—but Nexus gives you the stateful multi-user server backend around it:'
          }}
        </p>

        <div class="cy-map-wrap">
          <table class="cy-map-table">
            <thead>
              <tr>
                <th>{{ isZh ? '工程挑战' : 'Infrastructure Requirement' }}</th>
                <th>{{ isZh ? '使用进程内框架自研' : 'Building Yourself on Raw Libraries' }}</th>
                <th>{{ isZh ? '使用 Cybros Nexus' : 'Built into Cybros Nexus' }}</th>
              </tr>
            </thead>
            <tbody>
              <tr>
                <td><strong>{{ isZh ? '进程重启与断线恢复' : 'Process Crashes & Deploys' }}</strong></td>
                <td>{{ isZh ? '更新重启易丢失运行中长任务或重复执行非幂等工具' : 'Deployments drop in-flight loops or double-run side-effecting tools' }}</td>
                <td>{{ isZh ? '任务状态持久化在 PostgreSQL；按副作用声明区分超时重试与 uncertain 人工裁决' : 'Postgres-backed claims & effect profiles safely separate timeouts from uncertain effects' }}</td>
              </tr>
              <tr>
                <td><strong>{{ isZh ? '长上下文与缓存成本' : 'Long Context & Cache Cost' }}</strong></td>
                <td>{{ isZh ? '手动截断历史极易破坏前缀字节一致性导致缓存失效、账单翻倍' : 'Ad-hoc truncation breaks prefix bytes and invalidates paid prompt caches' }}</td>
                <td>{{ isZh ? '内核级前缀不可变保证 + 优先剪枝旧工具结果 + 可覆写的摘要压缩器' : 'Immutable prefix sealing + tool-result pruning before summarization + request-kind cache TTLs' }}</td>
              </tr>
              <tr>
                <td><strong>{{ isZh ? '多用户 SSO 与预算账本' : 'Multi-User SSO & Budgets' }}</strong></td>
                <td>{{ isZh ? '需从零开发 OIDC 登录、工作区 ACL、余额扣减与超限暂停逻辑' : 'Build OIDC auth, workspace ACLs, and usage ledgers yourself' }}</td>
                <td>{{ isZh ? '内置 OIDC/OAuth2 SSO、工作区/会话权限、成员余额、Agent 津贴与会话限额' : 'Built-in OIDC/OAuth2 SSO, concealing ACLs, member balances, allowances & session caps' }}</td>
              </tr>
              <tr>
                <td><strong>{{ isZh ? '跨机器工具与托管 MCP' : 'Remote Runners & MCP OAuth' }}</strong></td>
                <td>{{ isZh ? '需自建内网穿透、令牌轮换、MCP OAuth 回调与 Range 文件流' : 'Custom tunnels, token rotation, MCP OAuth state, and file streaming' }}</td>
                <td>{{ isZh ? '标准出站 Executor 收件箱、人类托管 HTTP MCP OAuth 2.1 与 Range 产物上传' : 'Standard outbound Executor inbox, managed HTTP MCP OAuth 2.1, and ranged uploads' }}</td>
              </tr>
            </tbody>
          </table>
        </div>
      </div>
    </section>

    <!-- TAB 3: STANDALONE CLIS -->
    <section v-if="tab === 'cli'" class="cy-section" style="border-bottom: none;">
      <div class="cy-container">
        <h2 class="cy-h2" style="margin-top: 0;">
          {{ isZh ? '不止于单机终端：既是顶级 Coding Agent，还能委托原生 CLI 并全天候在线' : 'Beyond a Single Laptop Terminal: Always-On, Multi-Machine & Team-Ready' }}
        </h2>
        <p class="cy-lead" style="margin-bottom: 26px;">
          {{
            isZh
              ? 'rho 自身具备对标 Claude Code、Codex 与 OpenCode 的编程能力，还可以通过 rho-acp-client 直接委托你机器上的 ACP 智能体会话——同时补齐了单机 CLI 没有的全天候个人中枢与团队能力：'
              : 'rho matches the coding bar of Claude Code, Codex, and OpenCode—and can delegate to external ACP sessions via rho-acp-client—while adding what a local CLI lacks:'
          }}
        </p>

        <div class="cy-three-cards">
          <div class="cy-card">
            <h3 class="cy-h3">{{ isZh ? '常驻 NAS / 云端，手机随时接续' : 'Runs on NAS/VPS, Steer from Mobile' }}</h3>
            <p style="color: var(--cy-ink-secondary); font-size: 14px; line-height: 1.65; margin: 0;">
              {{
                isZh
                  ? '在桌面发起重构或长测试，合上电脑出门后在手机浏览器或 Telegram 里审批命令、看改动差异并继续对话。'
                  : 'Start a refactor at your desk, close your laptop, approve held commands from mobile Web or Telegram, and inspect inline file diffs.'
              }}
            </p>
          </div>
          <div class="cy-card">
            <h3 class="cy-h3">{{ isZh ? '一个会话跨多台电脑与容器执行' : 'One Session Across Multiple Machines' }}</h3>
            <p style="color: var(--cy-ink-secondary); font-size: 14px; line-height: 1.65; margin: 0;">
              {{
                isZh
                  ? '同时连接你的 Mac 笔记本、家里 Linux GPU 服务器与测试容器 Runner，按需切换目标机器或附着实时 WebRTC 终端。'
                  : 'Connect Runners on your MacBook, a home Linux GPU box, and a staging container—and attach live WebRTC PTY terminals when needed.'
              }}
            </p>
          </div>
          <div class="cy-card">
            <h3 class="cy-h3">{{ isZh ? '从个人平滑升级到多人团队治理' : 'Scales from Solo User to Governed Team' }}</h3>
            <p style="color: var(--cy-ink-secondary); font-size: 14px; line-height: 1.65; margin: 0;">
              {{
                isZh
                  ? '当你想和队友共享模型池与项目工作区时，直接开启企业 SSO、成员邀请与额度预算，无需迁移技术栈。'
                  : 'Invite teammates with OIDC/OAuth 2.0 SSO, share account-wide workspaces, and allocate per-member balances without changing stacks.'
              }}
            </p>
          </div>
        </div>
      </div>
    </section>
  </MarketingShell>
</template>

<style scoped>
.cy-compare-tabs {
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
}

.cy-compare-tab {
  padding: 9px 14px;
  border-radius: 8px;
  border: 1px solid var(--cy-border-strong);
  background: var(--cy-bg-elevated);
  color: var(--cy-ink-secondary);
  font-size: 13px;
  font-weight: 650;
  cursor: pointer;
  max-width: 100%;
  text-align: left;
}

.cy-compare-tab.is-active {
  background: var(--cy-ink);
  color: var(--cy-bg);
  border-color: var(--cy-ink);
}

.cy-three-cards {
  display: grid;
  grid-template-columns: repeat(3, minmax(0, 1fr));
  gap: 20px;
}

.cy-three-cards > * {
  min-width: 0;
}

@media (max-width: 900px) {
  .cy-three-cards {
    grid-template-columns: minmax(0, 1fr);
  }
}

.cy-map-wrap {
  width: 100%;
  max-width: 100%;
  overflow-x: auto;
  -webkit-overflow-scrolling: touch;
  border: 1px solid var(--cy-border);
  border-radius: 12px;
  background: var(--cy-bg-elevated);
}

.cy-map-table {
  width: 100%;
  min-width: 620px;
  border-collapse: collapse;
  font-size: 13.8px;
  text-align: left;
}

.cy-map-table th,
.cy-map-table td {
  padding: 13px 16px;
  border-bottom: 1px solid var(--cy-border);
  vertical-align: top;
  line-height: 1.6;
}

.cy-map-table th {
  background: var(--cy-bg-subtle);
  font-weight: 700;
  color: var(--cy-ink);
}

.cy-map-table tr:last-child td {
  border-bottom: none;
}
</style>
