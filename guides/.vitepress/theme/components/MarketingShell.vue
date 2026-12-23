<script setup lang="ts">
import { computed } from 'vue'

const props = withDefaults(
  defineProps<{
    lang?: 'en' | 'zh'
    active?: 'home' | 'product' | 'use-cases' | 'compare' | 'enterprise'
  }>(),
  {
    lang: 'en',
    active: 'home',
  },
)

const isZh = computed(() => props.lang === 'zh')
const prefix = computed(() => (isZh.value ? '/zh' : ''))

const navItems = computed(() =>
  isZh.value
    ? [
        { id: 'home', label: '概览', href: '/zh/' },
        { id: 'product', label: '产品与架构', href: '/zh/product' },
        { id: 'use-cases', label: '个人与团队场景', href: '/zh/use-cases' },
        { id: 'compare', label: '方案对比', href: '/zh/compare' },
        { id: 'enterprise', label: '私有部署 · SSO · 预算', href: '/zh/enterprise' },
      ]
    : [
        { id: 'home', label: 'Overview', href: '/' },
        { id: 'product', label: 'Product', href: '/product' },
        { id: 'use-cases', label: 'Pro & Team Use Cases', href: '/use-cases' },
        { id: 'compare', label: 'Compare', href: '/compare' },
        { id: 'enterprise', label: 'Self-Host · SSO · Budgets', href: '/enterprise' },
      ],
)
</script>

<template>
  <div class="cy-marketing">
    <nav class="cy-subnav" :aria-label="isZh ? '产品导航' : 'Product navigation'">
      <div class="cy-container cy-subnav-inner">
        <a
          v-for="item in navItems"
          :key="item.id"
          :href="item.href"
          class="cy-subnav-link"
          :class="{ 'is-active': active === item.id }"
        >
          {{ item.label }}
        </a>
      </div>
    </nav>

    <slot />

    <footer class="cy-footer">
      <div class="cy-container">
        <div class="cy-footer-grid">
          <div>
            <div style="font-weight: 800; font-size: 18px; color: var(--cy-ink); letter-spacing: -0.02em; margin-bottom: 10px;">
              Cybros
            </div>
            <p style="margin: 0 0 14px; max-width: 340px; line-height: 1.6;">
              {{
                isZh
                  ? '专为 Pro 个人用户（个人服务器 / NAS / 云 VPS）与技术团队（多用户协作 / 预算管理 / 企业 SSO）打造的私有化托管 Agent 平台。'
                  : 'Self-hosted managed agent platform built for Pro users (home servers, NAS, cloud VPS) and teams (multi-user workspaces, budgets, OIDC/OAuth2 SSO).'
              }}
            </p>
            <div style="display: flex; gap: 8px; flex-wrap: wrap;">
              <span class="cy-badge cy-badge-emerald">Self-Hosted</span>
              <span class="cy-badge">SSO + Budgets</span>
              <span class="cy-badge">Ruby · TS · Rust</span>
            </div>
          </div>

          <div>
            <h3 class="cy-footer-title">{{ isZh ? '产品与选型' : 'Product' }}</h3>
            <ul class="cy-footer-list">
              <li><a :href="`${prefix}/product`">{{ isZh ? '产品与架构' : 'Product Architecture' }}</a></li>
              <li><a :href="`${prefix}/use-cases`">{{ isZh ? 'Pro 个人与团队场景' : 'Pro & Team Scenarios' }}</a></li>
              <li><a :href="`${prefix}/compare`">{{ isZh ? '与托管平台对比' : 'Compare Platforms' }}</a></li>
              <li><a :href="`${prefix}/enterprise`">{{ isZh ? '私有部署、SSO 与预算治理' : 'Self-Host, SSO & Budgets' }}</a></li>
              <li><a :href="`${prefix}/overview/roadmap`">{{ isZh ? '产品路线图' : 'Roadmap' }}</a></li>
            </ul>
          </div>

          <div>
            <h3 class="cy-footer-title">{{ isZh ? '使用与开发文档' : 'Documentation' }}</h3>
            <ul class="cy-footer-list">
              <li><a :href="`${prefix}/docs`">{{ isZh ? '文档总览' : 'Documentation Hub' }}</a></li>
              <li><a :href="`${prefix}/get-started/install`">{{ isZh ? '5 分钟安装部署' : '5-Minute Install' }}</a></li>
              <li><a :href="`${prefix}/use/`">{{ isZh ? '第一个 Agent：rho' : 'First Agent: rho' }}</a></li>
              <li><a :href="`${prefix}/build/`">{{ isZh ? '构建自定义 Agent' : 'Build Custom Agents' }}</a></li>
              <li><a :href="`${prefix}/runners/`">{{ isZh ? 'Runners 与工具提供方' : 'Runners & Tool Providers' }}</a></li>
              <li><a :href="`${prefix}/operate/deployment-layouts`">{{ isZh ? '运维、SSO 与预算管理' : 'Operate, SSO & Budgets' }}</a></li>
            </ul>
          </div>

          <div>
            <h3 class="cy-footer-title">{{ isZh ? '契约与源码' : 'Reference & Source' }}</h3>
            <ul class="cy-footer-list">
              <li><a :href="`${prefix}/reference/`">{{ isZh ? 'API 参考索引' : 'API Reference' }}</a></li>
              <li><a :href="`${prefix}/reference/openapi`">OpenAPI 3.2</a></li>
              <li><a :href="`${prefix}/reference/agent-api`">Agent API v1</a></li>
              <li><a :href="`${prefix}/reference/platform-api`">Platform API v1</a></li>
              <li><a href="/llms.txt">llms.txt</a></li>
              <li><a href="https://github.com/jasl/cybros.ai" target="_blank" rel="noreferrer">GitHub (jasl/cybros.ai)</a></li>
            </ul>
          </div>
        </div>

        <div class="cy-footer-bottom">
          <span>
            {{
              isZh
                ? 'Nexus 采用 O’Saasy 许可证；SDK、rho、Runner 及仓库其余组件默认采用 MIT 许可证。'
                : 'Nexus is licensed under the O’Saasy License; SDKs, rho, runners, and the rest of the repository default to MIT.'
            }}
          </span>
          <span>
            <a :href="isZh ? '/' : '/zh/'" style="color: var(--cy-emerald); text-decoration: none; font-weight: 600;">
              {{ isZh ? 'Switch to English →' : '切换至简体中文 →' }}
            </a>
          </span>
        </div>
      </div>
    </footer>
  </div>
</template>
