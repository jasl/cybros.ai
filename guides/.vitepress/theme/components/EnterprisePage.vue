<script setup lang="ts">
import { computed } from 'vue'
import MarketingShell from './MarketingShell.vue'

const props = withDefaults(defineProps<{ lang?: 'en' | 'zh' }>(), { lang: 'en' })
const isZh = computed(() => props.lang === 'zh')
const prefix = computed(() => (isZh.value ? '/zh' : ''))

const pillars = computed(() =>
  isZh.value
    ? [
        {
          title: '灵活的私有化载体：个人服务器、NAS、云 VPS 与 Dokploy',
          body: '只需 Docker Compose v2 即可在单机拉起 PostgreSQL、Nexus 与 rho（所有数据集中在单一目录，极易挂载到群晖/TrueNAS/Unraid 等 NAS 持久卷）。支持家用局域网直连，也提供开箱即用的 Dokploy + Traefik HTTPS 反向代理模板，实现个人云服务器或团队主机的零运维部署与一键备份回滚。',
        },
        {
          title: '企业与团队单点登录（OIDC & OAuth 2.0 SSO）',
          body: '管理员可在控制台接入 GitLab、Google Workspace、Microsoft Entra ID、Okta、Keycloak、Authentik 等标准 OIDC 或 OAuth 2.0 身份源。支持「密码+SSO 混合模式」平滑过渡至「强制仅 SSO 模式（SSO-only）」，支持首次登录自动建号（JIT）与指定群组准入；rho 浏览器授权与 cmctl 终端设备码登录均无缝走同一套 SSO，并提供离线应急重绑命令（member_recovery:mint_sso）。',
        },
        {
          title: '用量统计、成本护栏与隐私保护边界',
          body: '一次设定组织计费单位（默认 USD，可自定义），按模型价格自动核算每次调用消费；会话成员可随时为单个对话设置 cost_limit 上限（触顶自动挂起，调高后原地重试不丢已完成工作）。管理员仅看全局聚合用量与延迟分位报表，绝不窥探成员私密会话内容或单个 Agent 活动明细。',
        },
        {
          title: '单账户协作模型与隐身级会话权限',
          body: '类似私有化 GitLab / Discourse，一套实例对应一个高信任团队 Account。工作区支持个人私有（Private）与全团队共享（Account-Wide，支持随时重命名与所有权移交）；每个对话支持默认级别与逐成员授权（full / read / none，其中 none 对无权成员在列表、搜索、事件流中彻底隐身，绝不返回暴露存在性的 403）。',
        },
        {
          title: '三权分立凭据平面与纯出站 Runner 网络',
          body: '每个令牌在签发瞬间即永久锁定所属平面（Platform 设置治理、Member 数据读写、Executor 单地址收件箱），杜绝跨平面提权。家里或办公室的开发机、GPU 服务器作为 Runner 仅需向外发起 HTTPS 请求即可领取任务，无需公网 IP 或开放任何入站防火墙端口；所有外部不可信内容均经过内核审批阶段（bypass / ask / rules）。',
        },
        {
          title: '可配置保留策略、全量流式导出与多语言界面',
          body: '默认保留 90 天精细模型轮次与工具详情（可按团队需求调整天数或设为永久保留），清理细节后依然永久保留对话问答与用量汇总。支持流式导出工作区全量 JSONL.gz 数据包与单会话诊断包；Nexus 控制台原生内置英文与简体中文界面切换。',
        },
      ]
    : [
        {
          title: 'Flexible Self-Hosting: Home Server, NAS, Cloud VPS & Dokploy',
          body: 'Deploy PostgreSQL, Nexus, and rho on any Linux/macOS Docker Compose v2 host with all persistent state under one directory—ideal for NAS volumes (Synology, TrueNAS, Unraid), Mac minis, or cloud VMs. Supports direct LAN mode and ships a ready-to-run Dokploy + Traefik HTTPS template alongside built-in backups and rolling updates.',
        },
        {
          title: 'Team & Enterprise Single Sign-On (OIDC & OAuth 2.0 SSO)',
          body: 'Connect GitLab, Google Workspace, Microsoft Entra ID, Okta, Keycloak, or Authentik under Administration → Authentication. Start in mixed mode and switch to enforced SSO-only once active members are linked; optionally enable Just-In-Time (JIT) registration with group gating. Both rho browser OAuth and cmctl --device authenticate seamlessly through SSO, backed by host-level member_recovery:mint_sso.',
        },
        {
          title: 'Usage Analytics & Conversation Cost Limits Without Content Surveillance',
          body: 'Set your Account cost unit once to meter priced model calls automatically, and set per-Conversation cost_limit guards that pause model admission cleanly for retry without losing completed work. Admins see account-wide aggregate analytics and latency percentiles—never private conversations or per-Agent activity.',
        },
        {
          title: 'Workspaces & Concealing Conversation ACLs',
          body: 'Modeled like self-hosted GitLab or Discourse: one installation serves one Account of trusted members. Workspaces are Private or Account-Wide (with rename and ownership transfer), while individual Conversations enforce full, read, or none—where none conceals the conversation completely across lists, search, runs, and streams.',
        },
        {
          title: 'Three Mint-Frozen Credential Planes & Outbound-Only Runners',
          body: 'Every token is permanently locked at issuance to Platform (/api/v1), Member (/agent_api/v1), or Executor Transport (/agent_api/v1/executor). Workstation and server Runners dial outbound HTTPS only—zero inbound ports or port-forwarding required—while untrusted model outputs and ingress messages cross glob approval rules.',
        },
        {
          title: 'Configurable Retention, Streaming Exports & Bilingual UI',
          body: 'Retain full execution details for 90 days by default (configurable or off) while keeping prompts, final answers, and usage totals permanently. Stream gzipped JSONL workspace exports at any time, and switch the Nexus console per browser between English and Simplified Chinese.',
        },
      ],
)
</script>

<template>
  <MarketingShell :lang="lang" active="enterprise">
    <section class="cy-section cy-grid-backdrop">
      <div class="cy-container">
        <span class="cy-eyebrow">
          <span class="cy-eyebrow-dot" />
          {{ isZh ? '私有部署 · 企业 SSO · 多用户预算治理' : 'Self-Hosting, SSO & Multi-User Governance' }}
        </span>
        <h1 class="cy-h1" style="max-width: 920px;">
          {{
            isZh
              ? '从个人 NAS/VPS 到百人技术团队，数据自主、身份可控、账单透明。'
              : 'From Personal NAS to Multi-User Team Cloud—Governed & Sovereign.'
          }}
        </h1>
        <p class="cy-lead">
          {{
            isZh
              ? '兼顾个人自托管的极简体验与团队协作所需的单点登录（SSO）、多级预算额度、工作区隔离及备份升级闭环。'
              : 'Simple enough for a single home server or cloud VM, with built-in OIDC/OAuth 2.0 SSO, multi-user budget ledgers, workspace ACLs, and safe rolling operations for teams.'
          }}
        </p>

        <div class="cy-btn-row" style="margin-top: 24px;">
          <a :href="`${prefix}/operate/deployment-layouts`" class="cy-btn cy-btn-emerald">
            {{ isZh ? '部署拓扑（NAS / VPS / Dokploy）' : 'Deployment Layouts' }} →
          </a>
          <a :href="`${prefix}/operate/enterprise-sign-in`" class="cy-btn cy-btn-secondary">
            {{ isZh ? '配置团队 SSO 单点登录' : 'Configure Team SSO' }}
          </a>
          <a :href="`${prefix}/operate/retention-usage-budgets`" class="cy-btn cy-btn-secondary">
            {{ isZh ? '保留策略、用量与成本上限' : 'Retention, Usage & Cost' }}
          </a>
        </div>
      </div>
    </section>

    <section class="cy-section">
      <div class="cy-container">
        <div class="cy-two-grid">
          <div v-for="(p, idx) in pillars" :key="idx" class="cy-card">
            <span class="cy-badge cy-badge-emerald" style="margin-bottom: 12px;">0{{ idx + 1 }}</span>
            <h2 class="cy-h3" style="font-size: 1.22rem; margin-bottom: 10px;">{{ p.title }}</h2>
            <p style="margin: 0; color: var(--cy-ink-secondary); font-size: 14px; line-height: 1.68;">
              {{ p.body }}
            </p>
          </div>
        </div>
      </div>
    </section>

    <!-- Licensing Clarity -->
    <section class="cy-section" style="background: var(--cy-bg-subtle); border-bottom: none;">
      <div class="cy-container">
        <div class="cy-card cy-license-card">
          <span class="cy-badge cy-badge-amber" style="margin-bottom: 12px;">Open Source &amp; O’Saasy Licensing</span>
          <h2 class="cy-h2" style="margin-top: 4px;">
            {{ isZh ? '全部功能完整开放给自托管用户，无阉割社区版' : '100% Feature-Complete Self-Hosting—No Artificial SSO or Budget Paywalls' }}
          </h2>
          <p style="color: var(--cy-ink-secondary); line-height: 1.7; font-size: 14.5px; max-width: 840px; margin: 0 0 20px;">
            {{
              isZh
                ? '不同于许多把 SSO 登录和预算管控锁进昂贵「企业版」的软件，Cybros 在公开仓库中完整提供 SSO、多用户预算与全部内核能力，零强制联网遥测：'
                : 'Unlike platforms that lock SSO and budget controls behind an enterprise paywall, every Cybros self-hosted installation includes full OIDC/OAuth 2.0 SSO, multi-user budgets, and zero phone-home telemetry:'
            }}
          </p>
          <div class="cy-two-grid">
            <div style="padding: 16px; border-radius: 10px; background: var(--cy-bg-subtle); border: 1px solid var(--cy-border); min-width: 0;">
              <strong style="display: block; margin-bottom: 6px; color: var(--cy-ink);">
                MIT License — SDKs, rho, Runners, cmctl &amp; Installer
              </strong>
              <span style="font-size: 13.8px; color: var(--cy-ink-secondary); line-height: 1.6;">
                {{
                  isZh
                    ? '所有客户端 SDK（Ruby / TypeScript / Rust）、默认智能体 rho 及其全部插件、执行器库与运维工具均采用宽松的 MIT 协议，可自由嵌入任何商业或闭源产品。'
                    : 'All three SDKs, the entire rho agent and plugin suite, runner libraries, cmctl, and installers are MIT-licensed—embeddable in any proprietary or open-source software.'
                }}
              </span>
            </div>
            <div style="padding: 16px; border-radius: 10px; background: var(--cy-bg-subtle); border: 1px solid var(--cy-border); min-width: 0;">
              <strong style="display: block; margin-bottom: 6px; color: var(--cy-ink);">
                O’Saasy License — Nexus Kernel (nexus/)
              </strong>
              <span style="font-size: 13.8px; color: var(--cy-ink-secondary); line-height: 1.6;">
                {{
                  isZh
                    ? '个人与企业团队可完全免费在自有服务器、NAS 或私有云上部署、修改 Nexus（含 SSO 与预算功能），或作为支撑自有商业产品的后端；仅限制直接将 Nexus 包装成竞争性托管 SaaS 售卖。'
                    : 'Free to self-host, modify, and run for personal use, internal teams (including SSO & budgets), or powering your own commercial products; restricts only reselling Nexus itself as a competing hosted SaaS.'
                }}
              </span>
            </div>
          </div>
          <div style="margin-top: 22px;">
            <a :href="`${prefix}/docs`" class="cy-btn cy-btn-primary">
              {{ isZh ? '进入完整中文技术与运维文档 →' : 'Read Technical & Operations Docs →' }}
            </a>
          </div>
        </div>
      </div>
    </section>
  </MarketingShell>
</template>

<style scoped>
.cy-two-grid {
  display: grid;
  grid-template-columns: repeat(2, minmax(0, 1fr));
  gap: 20px;
}

.cy-two-grid > * {
  min-width: 0;
}

@media (max-width: 820px) {
  .cy-two-grid {
    grid-template-columns: minmax(0, 1fr);
  }
}

.cy-license-card {
  padding: 28px;
}

@media (max-width: 640px) {
  .cy-license-card {
    padding: 18px;
  }
}
</style>
