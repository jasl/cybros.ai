import { mkdir, readFile, writeFile } from 'node:fs/promises'
import { dirname, join } from 'node:path'
import { defineConfig, type DefaultTheme, type SiteConfig } from 'vitepress'

const title = 'Cybros'
const description =
  'Self-hosted managed agent infrastructure for Pro personal servers, NAS, cloud VPS, and multi-user teams: Nexus, rho, and outbound-only runners.'

// The public website and documentation site. Markdown under guides/ is the
// source; the internal contributor manual under docs/ is not part of this site.
export default defineConfig({
  title,
  description,
  cleanUrls: true,
  lastUpdated: true,

  head: [
    ['link', { rel: 'icon', type: 'image/svg+xml', href: '/favicon.svg' }],
    ['link', { rel: 'preconnect', href: 'https://fonts.googleapis.com' }],
    ['link', { rel: 'preconnect', href: 'https://fonts.gstatic.com', crossorigin: '' }],
    [
      'link',
      {
        rel: 'stylesheet',
        href: 'https://fonts.googleapis.com/css2?family=JetBrains+Mono:wght@400;500;600;700&family=Plus+Jakarta+Sans:wght@400;500;600;700;800&display=swap',
      },
    ],
  ],

  buildEnd: writeLlmExports,

  markdown: {
    config(md) {
      // Prompt macros such as `{{agent}}` appear in inline code throughout the
      // reference. Fenced blocks are already rendered verbatim; inline code is
      // not, and Vue would otherwise compile the mustache as an expression.
      const renderInlineCode = md.renderer.rules.code_inline!
      md.renderer.rules.code_inline = (tokens, index, options, env, self) => {
        if (tokens[index].content.includes('{{')) {
          return `<code v-pre>${md.utils.escapeHtml(tokens[index].content)}</code>`
        }
        return renderInlineCode(tokens, index, options, env, self)
      }
    },
  },

  locales: {
    root: {
      label: 'English',
      lang: 'en-US',
      themeConfig: {
        nav: [
          { text: 'Product', link: '/product', activeMatch: '^/product(/|$)' },
          { text: 'Use Cases', link: '/use-cases', activeMatch: '^/use-cases(/|$)' },
          { text: 'Compare', link: '/compare', activeMatch: '^/compare(/|$)' },
          { text: 'Self-Hosting', link: '/enterprise', activeMatch: '^/enterprise(/|$)' },
          {
            text: 'Docs',
            link: '/docs',
            activeMatch: '^/(docs|overview|get-started|use|build|runners|operate)(/|$)',
          },
          { text: 'Reference', link: '/reference/', activeMatch: '^/reference/' },
        ],
        sidebar: {
          '/docs': docsSidebar('docs'),
          '/overview/': docsSidebar('start'),
          '/get-started/': docsSidebar('start'),
          '/use/': docsSidebar('rho'),
          '/build/': docsSidebar('build'),
          '/runners/': docsSidebar('runners'),
          '/operate/': docsSidebar('operate'),
          '/reference/': referenceSidebar(),
        },
        editLink: {
          pattern: 'https://github.com/jasl/cybros.ai/edit/main/guides/:path',
          text: 'Edit this page',
        },
        footer: {
          message:
            'Nexus is licensed O\u2019Saasy. SDKs, rho, runners, and the rest of the repository default to MIT.',
        },
      },
    },
    zh: {
      label: '简体中文',
      lang: 'zh-CN',
      link: '/zh/',
      description:
        '面向 Pro 个人服务器、NAS、云 VPS 与多用户团队的私有化托管 Agent 平台：Nexus 内核、rho 智能体与纯出站执行器。',
      themeConfig: {
        nav: [
          { text: '产品', link: '/zh/product', activeMatch: '^/zh/product(/|$)' },
          { text: '应用场景', link: '/zh/use-cases', activeMatch: '^/zh/use-cases(/|$)' },
          { text: '方案对比', link: '/zh/compare', activeMatch: '^/zh/compare(/|$)' },
          { text: '私有部署与治理', link: '/zh/enterprise', activeMatch: '^/zh/enterprise(/|$)' },
          {
            text: '使用文档',
            link: '/zh/docs',
            activeMatch: '^/zh/(docs|overview|get-started|use|build|runners|operate)(/|$)',
          },
          { text: 'API 参考', link: '/zh/reference/', activeMatch: '^/zh/reference/' },
        ],
        sidebar: {
          '/zh/docs': zhDocsSidebar('docs'),
          '/zh/overview/': zhDocsSidebar('start'),
          '/zh/get-started/': zhDocsSidebar('start'),
          '/zh/use/': zhDocsSidebar('rho'),
          '/zh/build/': zhDocsSidebar('build'),
          '/zh/runners/': zhDocsSidebar('runners'),
          '/zh/operate/': zhDocsSidebar('operate'),
          '/zh/reference/': zhReferenceSidebar(),
        },
        docFooter: {
          prev: '上一篇',
          next: '下一篇',
        },
        darkModeSwitchLabel: '外观主题',
        lightModeSwitchTitle: '切换到浅色模式',
        darkModeSwitchTitle: '切换到深色模式',
        sidebarMenuLabel: '文档导航',
        returnToTopLabel: '回到顶部',
        langMenuLabel: '切换语言',
        outline: {
          level: [2, 3],
          label: '本页目录',
        },
        editLink: {
          pattern: 'https://github.com/jasl/cybros.ai/edit/main/guides/:path',
          text: '在 GitHub 上编辑此页',
        },
        footer: {
          message:
            'Nexus 采用 O\u2019Saasy 许可协议；SDK、rho、Runner 及仓库其余部分默认采用 MIT 协议。',
        },
      },
    },
  },

  themeConfig: {
    search: {
      provider: 'local',
      options: {
        locales: {
          zh: {
            translations: {
              button: {
                buttonText: '搜索文档',
                buttonAriaLabel: '搜索文档',
              },
              modal: {
                noResultsText: '未找到匹配结果',
                resetButtonTitle: '清除查询条件',
                footer: {
                  selectText: '选择',
                  navigateText: '切换',
                  closeText: '关闭',
                },
              },
            },
          },
        },
      },
    },
    socialLinks: [{ icon: 'github', link: 'https://github.com/jasl/cybros.ai' }],
    outline: [2, 3],
  },
})

function docsSidebar(
  activeSection: 'docs' | 'start' | 'rho' | 'build' | 'runners' | 'operate',
): DefaultTheme.SidebarItem[] {
  return [
    {
      text: '1. Get Started',
      collapsed: activeSection !== 'docs' && activeSection !== 'start',
      items: [
        { text: 'Documentation Home', link: '/docs' },
        { text: 'What is Cybros?', link: '/overview/what-is-cybros' },
        { text: 'Install the Stack', link: '/get-started/install' },
        { text: 'Install with an Agent', link: '/get-started/install-with-an-agent' },
        { text: 'Release & Compatibility', link: '/overview/release-and-compatibility' },
        { text: 'Roadmap', link: '/overview/roadmap' },
      ],
    },
    {
      text: '2. How It Works',
      collapsed: activeSection !== 'docs' && activeSection !== 'start',
      items: [
        { text: 'Core Concepts', link: '/overview/core-concepts' },
        { text: 'Architecture & Topology', link: '/overview/architecture' },
        { text: 'Security & Trust Model', link: '/runners/security-model' },
        { text: 'Coming from Managed Agents', link: '/overview/coming-from-managed-agents' },
      ],
    },
    {
      text: '3. First Agent: rho',
      collapsed: activeSection !== 'rho' && activeSection !== 'docs',
      items: [
        { text: 'Meet rho & Onboarding', link: '/use/' },
        { text: 'First CLI Walkthrough', link: '/get-started/first-conversation' },
        { text: 'Connect a Host Installation', link: '/get-started/connect-a-host-installation' },
        { text: 'Conversations & Steering', link: '/use/conversations' },
        { text: 'Approvals & Questions', link: '/use/approvals-and-questions' },
        { text: 'Files, Images & Memory', link: '/use/files-images-memory' },
        { text: 'Models, Workspaces & Runners', link: '/use/models-workspaces-runners' },
        { text: 'Agent Presets', link: '/use/agent-presets' },
        { text: 'Bots & Subagent Roles', link: '/use/sub-agents' },
        { text: 'Scheduled Jobs', link: '/use/schedules' },
        { text: 'Plugins, Code Mode & Packages', link: '/use/plugins-and-code-mode' },
        { text: 'Telegram Bots', link: '/use/telegram' },
        { text: 'Editors (ACP)', link: '/use/editors-acp' },
        { text: 'Terminal Requests', link: '/use/terminal-requests' },
        { text: 'Troubleshooting', link: '/use/troubleshooting' },
      ],
    },
    {
      text: '4. Build Custom Agents',
      collapsed: activeSection !== 'build',
      items: [
        { text: 'Runtime Options & Overview', link: '/build/' },
        { text: 'Build Your Own Agent', link: '/get-started/build-an-agent' },
        { text: 'Agent API Quickstart', link: '/build/quickstart' },
        { text: 'Standalone SDK Agent', link: '/build/standalone-agent' },
        { text: 'Always-On & Offline Agents', link: '/build/offline-agents' },
        { text: 'HTTP MCP Agent', link: '/build/http-mcp-agent' },
        { text: 'Credentials & Planes', link: '/build/credentials-and-planes' },
        { text: 'Agents & Configuration', link: '/build/agents-and-configuration' },
        { text: 'Conversations & Inputs', link: '/build/conversations-and-inputs' },
        { text: 'Events & Streaming', link: '/build/events-and-streaming' },
        { text: 'Orchestration', link: '/build/orchestration' },
        { text: 'Approvals & Rules', link: '/build/approvals-and-rules' },
        { text: 'Lifecycle Hooks', link: '/build/lifecycle-hooks' },
        { text: 'Schedules & Quiet Monitoring', link: '/build/schedules' },
        { text: 'Memory, Store & Uploads', link: '/build/memory-store-and-uploads' },
        { text: 'Direct Model Calls', link: '/build/direct-model-calls' },
        { text: 'Errors & Recovery', link: '/build/errors-and-recovery' },
        { text: 'Usage & Cost', link: '/build/usage-and-cost' },
        { text: 'SDKs Overview', link: '/build/sdks' },
        { text: 'Ruby SDK', link: '/build/sdk-ruby' },
        { text: 'TypeScript SDK', link: '/build/sdk-typescript' },
        { text: 'Rust SDK', link: '/build/sdk-rust' },
        { text: 'Nexus Dev on macOS', link: '/get-started/install-on-macos' },
      ],
    },
    {
      text: '5. Runners & Tool Providers',
      collapsed: activeSection !== 'runners',
      items: [
        { text: 'Overview', link: '/runners/' },
        { text: 'Quickstart', link: '/runners/quickstart' },
        { text: 'Deploy & WebRTC Terminal', link: '/runners/deploy' },
        { text: 'Tools & Announcements', link: '/runners/tools-and-announcements' },
        { text: 'Claims & Results', link: '/runners/claims-and-results' },
        { text: 'Captures & Files', link: '/runners/captures-and-files' },
        { text: 'Tool Providers', link: '/runners/tool-providers' },
        { text: 'Monitor & Troubleshoot', link: '/runners/monitor-and-troubleshoot' },
      ],
    },
    {
      text: '6. Self-Host & Operate',
      collapsed: activeSection !== 'operate',
      items: [
        { text: 'Deployment Layouts', link: '/operate/deployment-layouts' },
        { text: 'Deploy with Dokploy', link: '/operate/dokploy' },
        { text: 'Status, Logs & Upgrades', link: '/operate/status-logs-upgrades' },
        { text: 'Backup & Restore', link: '/operate/backup-and-restore' },
        { text: 'Users & Recovery', link: '/operate/members' },
        { text: 'Enterprise Sign-In (SSO)', link: '/operate/enterprise-sign-in' },
        { text: 'Workspaces & Access', link: '/operate/workspaces-and-access' },
        { text: 'Workspace Data', link: '/operate/workspace-data' },
        { text: 'Export Retained Data', link: '/operate/export-data' },
        { text: 'Connect an Agent', link: '/operate/connect-agent' },
        { text: 'Inspect Agent Config', link: '/operate/configure-an-agent' },
        { text: 'Models & Providers', link: '/operate/models-and-providers' },
        { text: 'Reuse Model Definitions', link: '/operate/model-definitions' },
        { text: 'Retention, Usage & Cost', link: '/operate/retention-usage-budgets' },
        { text: 'Inspect & Recover Work', link: '/operate/work-console' },
        { text: 'Read & Cancel Inputs', link: '/operate/read-conversation-inputs' },
        { text: 'Inspect Running Corrections', link: '/operate/inspect-running-corrections' },
        { text: 'Organize a Conversation', link: '/operate/organize-conversation' },
        { text: 'Recover Cost Limits', link: '/operate/recover-conversation-cost' },
        { text: 'Schedules & Results', link: '/operate/schedules' },
        { text: 'cmctl CLI', link: '/operate/cmctl' },
      ],
    },
  ]
}

function zhDocsSidebar(
  activeSection: 'docs' | 'start' | 'rho' | 'build' | 'runners' | 'operate',
): DefaultTheme.SidebarItem[] {
  return [
    {
      text: '1. 开始使用',
      collapsed: activeSection !== 'docs' && activeSection !== 'start',
      items: [
        { text: '文档总览', link: '/zh/docs' },
        { text: 'Cybros 是什么', link: '/zh/overview/what-is-cybros' },
        { text: '安装默认套件', link: '/zh/get-started/install' },
        { text: '交给 Agent 自动安装', link: '/zh/get-started/install-with-an-agent' },
        { text: '发布与兼容性策略', link: '/zh/overview/release-and-compatibility' },
        { text: '路线图', link: '/zh/overview/roadmap' },
      ],
    },
    {
      text: '2. 工作原理',
      collapsed: activeSection !== 'docs' && activeSection !== 'start',
      items: [
        { text: '核心概念', link: '/zh/overview/core-concepts' },
        { text: '系统架构与拓扑', link: '/zh/overview/architecture' },
        { text: '安全与信任模型', link: '/zh/runners/security-model' },
        { text: '从托管 Agent 平台迁移', link: '/zh/overview/coming-from-managed-agents' },
      ],
    },
    {
      text: '3. 第一个 Agent：rho',
      collapsed: activeSection !== 'rho' && activeSection !== 'docs',
      items: [
        { text: '认识 rho 与首次上手', link: '/zh/use/' },
        { text: '首次 CLI 对话演练', link: '/zh/get-started/first-conversation' },
        { text: '连接宿主机安装的 rho', link: '/zh/get-started/connect-a-host-installation' },
        { text: '对话、介入与侧边分支', link: '/zh/use/conversations' },
        { text: '工具审批与追问表单', link: '/zh/use/approvals-and-questions' },
        { text: '文件、图片与长期记忆', link: '/zh/use/files-images-memory' },
        { text: '模型、工作区与执行器', link: '/zh/use/models-workspaces-runners' },
        { text: 'Agent 预设（Presets）', link: '/zh/use/agent-presets' },
        { text: 'Bot 与子智能体角色', link: '/zh/use/sub-agents' },
        { text: '定时任务', link: '/zh/use/schedules' },
        { text: '插件、Code Mode 与扩展包', link: '/zh/use/plugins-and-code-mode' },
        { text: 'Telegram 机器人', link: '/zh/use/telegram' },
        { text: '代码编辑器（ACP）', link: '/zh/use/editors-acp' },
        { text: '终端请求（rho run）', link: '/zh/use/terminal-requests' },
        { text: '故障排查', link: '/zh/use/troubleshooting' },
      ],
    },
    {
      text: '4. 构建自定义 Agent',
      collapsed: activeSection !== 'build',
      items: [
        { text: '接入选型与构建概览', link: '/zh/build/' },
        { text: '构建你自己的 Agent', link: '/zh/get-started/build-an-agent' },
        { text: 'Agent API 快速开始', link: '/zh/build/quickstart' },
        { text: '运行独立 SDK Agent', link: '/zh/build/standalone-agent' },
        { text: '全天候与离线恢复 Agent', link: '/zh/build/offline-agents' },
        { text: 'HTTP MCP 智能体实战', link: '/zh/build/http-mcp-agent' },
        { text: '凭据与权限平面', link: '/zh/build/credentials-and-planes' },
        { text: 'Agent 与配置声明', link: '/zh/build/agents-and-configuration' },
        { text: '会话与输入机制', link: '/zh/build/conversations-and-inputs' },
        { text: '持久事件与实时流', link: '/zh/build/events-and-streaming' },
        { text: 'DAG 与代码编排', link: '/zh/build/orchestration' },
        { text: '审批模式与规则', link: '/zh/build/approvals-and-rules' },
        { text: '生命周期钩子', link: '/zh/build/lifecycle-hooks' },
        { text: '定时调度与静默监控', link: '/zh/build/schedules' },
        { text: '记忆集合、KV 存储与上传', link: '/zh/build/memory-store-and-uploads' },
        { text: '直接模型调用', link: '/zh/build/direct-model-calls' },
        { text: '错误处理与恢复', link: '/zh/build/errors-and-recovery' },
        { text: '用量与成本控制', link: '/zh/build/usage-and-cost' },
        { text: '官方 SDK 总览', link: '/zh/build/sdks' },
        { text: 'Ruby SDK', link: '/zh/build/sdk-ruby' },
        { text: 'TypeScript SDK', link: '/zh/build/sdk-typescript' },
        { text: 'Rust SDK', link: '/zh/build/sdk-rust' },
        { text: 'macOS 本地开发 Nexus', link: '/zh/get-started/install-on-macos' },
      ],
    },
    {
      text: '5. Runners 与工具提供方',
      collapsed: activeSection !== 'runners',
      items: [
        { text: '概览', link: '/zh/runners/' },
        { text: '快速开始', link: '/zh/runners/quickstart' },
        { text: '部署 Runner 与交互终端', link: '/zh/runners/deploy' },
        { text: '工具定义与服务宣告', link: '/zh/runners/tools-and-announcements' },
        { text: '收件箱认领与结果提交', link: '/zh/runners/claims-and-results' },
        { text: '产物捕获与按需读文件', link: '/zh/runners/captures-and-files' },
        { text: '工具提供方池', link: '/zh/runners/tool-providers' },
        { text: '监控与故障排查', link: '/zh/runners/monitor-and-troubleshoot' },
      ],
    },
    {
      text: '6. 私有化部署与团队运维',
      collapsed: activeSection !== 'operate',
      items: [
        { text: '部署拓扑（NAS / 家用机 / VPS）', link: '/zh/operate/deployment-layouts' },
        { text: '使用 Dokploy 部署 HTTPS', link: '/zh/operate/dokploy' },
        { text: '状态监控、日志与升级', link: '/zh/operate/status-logs-upgrades' },
        { text: '备份与恢复', link: '/zh/operate/backup-and-restore' },
        { text: '用户管理与密码恢复', link: '/zh/operate/members' },
        { text: '企业与团队单点登录（SSO）', link: '/zh/operate/enterprise-sign-in' },
        { text: '工作区与权限控制', link: '/zh/operate/workspaces-and-access' },
        { text: '工作区数据管理', link: '/zh/operate/workspace-data' },
        { text: '导出保留数据与诊断包', link: '/zh/operate/export-data' },
        { text: '连接并管理 Agent', link: '/zh/operate/connect-agent' },
        { text: '查看 Agent 已发布配置', link: '/zh/operate/configure-an-agent' },
        { text: '模型与供应商配置', link: '/zh/operate/models-and-providers' },
        { text: '复用共享模型定义', link: '/zh/operate/model-definitions' },
        { text: '保留策略、用量与成本', link: '/zh/operate/retention-usage-budgets' },
        { text: '查看并恢复运行工作', link: '/zh/operate/work-console' },
        { text: '查看与取消排队输入', link: '/zh/operate/read-conversation-inputs' },
        { text: '审阅运行中介入指令', link: '/zh/operate/inspect-running-corrections' },
        { text: '整理与归档会话', link: '/zh/operate/organize-conversation' },
        { text: '恢复会话成本上限挂起', link: '/zh/operate/recover-conversation-cost' },
        { text: '管理定时任务与结果', link: '/zh/operate/schedules' },
        { text: 'cmctl 运维命令行', link: '/zh/operate/cmctl' },
      ],
    },
  ]
}

function referenceSidebar(): DefaultTheme.SidebarItem[] {
  return [
    {
      text: 'Reference',
      items: [
        { text: 'Index', link: '/reference/' },
        { text: 'OpenAPI 3.2', link: '/reference/openapi' },
        { text: 'Events', link: '/reference/events' },
        { text: 'Statuses', link: '/reference/statuses' },
        { text: 'Rate limits', link: '/reference/rate-limits' },
        { text: 'Kernel tools', link: '/reference/kernel-tools' },
        { text: 'Command line', link: '/reference/cli' },
        { text: 'Glossary', link: '/reference/glossary' },
      ],
    },
    {
      text: 'Agent API v1',
      collapsed: false,
      items: [
        { text: 'Common contract', link: '/reference/agent-api' },
        { text: 'Profile', link: '/reference/agent-api/profile' },
        { text: 'Agent configuration', link: '/reference/agent-api/profile-configuration' },
        { text: 'Named Agents', link: '/reference/agent-api/profile-agents' },
        { text: 'Memory collections', link: '/reference/agent-api/memory-collections' },
        { text: 'Profile memory collections', link: '/reference/agent-api/profile-memory' },
        { text: 'Profile prompt documents', link: '/reference/agent-api/profile-prompt-documents' },
        { text: 'Runs', link: '/reference/agent-api/runs' },
        { text: 'Attention', link: '/reference/agent-api/attention' },
        { text: 'Work report', link: '/reference/agent-api/work-report' },
        { text: 'Work analysis', link: '/reference/agent-api/work-analysis' },
        { text: 'Run tools', link: '/reference/agent-api/run-tools' },
        { text: 'Run orchestration', link: '/reference/agent-api/run-orchestration' },
        { text: 'Run steps', link: '/reference/agent-api/run-steps' },
        { text: 'Run statuses and failure', link: '/reference/agent-api/run-statuses' },
        { text: 'Run approval', link: '/reference/agent-api/run-approval' },
        { text: 'Run compaction', link: '/reference/agent-api/run-compaction' },
        { text: 'Run feeds', link: '/reference/agent-api/run-feeds' },
        { text: 'Prompt assembly', link: '/reference/agent-api/prompt-assembly' },
        { text: 'Tool assembly', link: '/reference/agent-api/tool-assembly' },
        { text: 'MCP connections', link: '/reference/agent-api/mcp-connections' },
        { text: 'Conversations', link: '/reference/agent-api/conversations' },
        { text: 'Conversation inputs', link: '/reference/agent-api/conversation-inputs' },
        { text: 'Conversation links', link: '/reference/agent-api/conversation-links' },
        { text: 'Conversation input fields', link: '/reference/agent-api/conversation-input-fields' },
        { text: 'Kernel mail', link: '/reference/agent-api/conversation-kernel-mail' },
        { text: 'Conversation turns', link: '/reference/agent-api/conversation-turns' },
        { text: 'Conversation context', link: '/reference/agent-api/conversation-context' },
        { text: 'Conversation feeds', link: '/reference/agent-api/conversation-feeds' },
        { text: 'Conversation memory', link: '/reference/agent-api/conversation-memory' },
        { text: 'Conversation history', link: '/reference/agent-api/conversation-history' },
        { text: 'Conversation export', link: '/reference/agent-api/conversation-export' },
        { text: 'Conversation reasoning', link: '/reference/agent-api/conversation-reasoning' },
        { text: 'Execution retention', link: '/reference/agent-api/execution-retention' },
        { text: 'Schedules', link: '/reference/agent-api/schedules' },
        { text: 'Triggers & Outbox', link: '/reference/agent-api/triggers-and-outbox' },
        { text: 'Workspaces', link: '/reference/agent-api/workspaces' },
        { text: 'Store entries', link: '/reference/agent-api/store-entries' },
        { text: 'InferenceRequests', link: '/reference/agent-api/inference-requests' },
        { text: 'Uploads', link: '/reference/agent-api/uploads' },
        { text: 'Models and providers', link: '/reference/agent-api/models' },
        { text: 'Executor', link: '/reference/agent-api/executor' },
        { text: 'Executor inbox', link: '/reference/agent-api/executor-inbox' },
        { text: 'Executor operations', link: '/reference/agent-api/executor-operations' },
        { text: 'Task realtime', link: '/reference/agent-api/task-realtime' },
        { text: 'Ingress speakers', link: '/reference/agent-api/ingress' },
      ],
    },
    {
      text: 'Platform API v1',
      collapsed: true,
      items: [
        { text: 'Common contract', link: '/reference/platform-api' },
        { text: 'Session', link: '/reference/platform-api/session' },
        { text: 'Profile', link: '/reference/platform-api/profile' },
        { text: 'Persona', link: '/reference/platform-api/persona' },
        { text: 'Agent settings', link: '/reference/platform-api/agents' },
        { text: 'Agent API keys', link: '/reference/platform-api/agent-api-keys' },
        { text: 'Managed Runners', link: '/reference/platform-api/runners' },
        { text: 'MCP connections', link: '/reference/platform-api/mcp-connections' },
        { text: 'Admin users', link: '/reference/platform-api/admin-users' },
        { text: 'Admin deployment', link: '/reference/platform-api/admin-deployment' },
        { text: 'Admin models', link: '/reference/platform-api/admin-models' },
        { text: 'Account retention', link: '/reference/platform-api/retention' },
        { text: 'Admin model usage', link: '/reference/platform-api/admin-model-usage' },
        { text: 'Provider authorization', link: '/reference/platform-api/provider-authorization' },
      ],
    },
    {
      text: 'OAuth',
      collapsed: true,
      items: [
        { text: 'Overview', link: '/reference/oauth' },
        { text: 'Application login', link: '/reference/oauth/application-login' },
        { text: 'Device flow', link: '/reference/oauth/device-flow' },
      ],
    },
  ]
}

function zhReferenceSidebar(): DefaultTheme.SidebarItem[] {
  return [
    {
      text: '参考总览',
      items: [
        { text: '参考索引', link: '/zh/reference/' },
        { text: 'OpenAPI 3.2 描述', link: '/zh/reference/openapi' },
        { text: '事件字典', link: '/zh/reference/events' },
        { text: '状态机与错误键', link: '/zh/reference/statuses' },
        { text: '速率限制', link: '/zh/reference/rate-limits' },
        { text: '内核工具', link: '/zh/reference/kernel-tools' },
        { text: '命令行参考', link: '/zh/reference/cli' },
        { text: '核心术语表', link: '/zh/reference/glossary' },
      ],
    },
    {
      text: 'Agent API v1',
      collapsed: false,
      items: [
        { text: '通用契约', link: '/zh/reference/agent-api' },
        { text: '当前成员档案（Profile）', link: '/zh/reference/agent-api/profile' },
        { text: 'Agent 配置声明', link: '/zh/reference/agent-api/profile-configuration' },
        { text: '命名 Agent', link: '/zh/reference/agent-api/profile-agents' },
        { text: '记忆集合（MemoryCollections）', link: '/zh/reference/agent-api/memory-collections' },
        { text: '个人记忆集合', link: '/zh/reference/agent-api/profile-memory' },
        { text: '提示词文档', link: '/zh/reference/agent-api/profile-prompt-documents' },
        { text: '运行（Runs）', link: '/zh/reference/agent-api/runs' },
        { text: '待处理关注项（Attention）', link: '/zh/reference/agent-api/attention' },
        { text: '工作用量报表', link: '/zh/reference/agent-api/work-report' },
        { text: '工作用量与延迟分析', link: '/zh/reference/agent-api/work-analysis' },
        { text: 'Run 工具目录与别名', link: '/zh/reference/agent-api/run-tools' },
        { text: 'Run 编排工具', link: '/zh/reference/agent-api/run-orchestration' },
        { text: 'Run 步骤语法', link: '/zh/reference/agent-api/run-steps' },
        { text: 'Run 状态与失败策略', link: '/zh/reference/agent-api/run-statuses' },
        { text: 'Run 审批规则', link: '/zh/reference/agent-api/run-approval' },
        { text: 'Run 上下文压缩', link: '/zh/reference/agent-api/run-compaction' },
        { text: 'Run 事件与流', link: '/zh/reference/agent-api/run-feeds' },
        { text: '提示词组装', link: '/zh/reference/agent-api/prompt-assembly' },
        { text: '工具组装与路由', link: '/zh/reference/agent-api/tool-assembly' },
        { text: 'MCP 连接查询', link: '/zh/reference/agent-api/mcp-connections' },
        { text: '会话（Conversations）', link: '/zh/reference/agent-api/conversations' },
        { text: '会话输入（Inputs）', link: '/zh/reference/agent-api/conversation-inputs' },
        { text: '会话通信链接', link: '/zh/reference/agent-api/conversation-links' },
        { text: '会话输入字段详解', link: '/zh/reference/agent-api/conversation-input-fields' },
        { text: '内核回执投递（Kernel mail）', link: '/zh/reference/agent-api/conversation-kernel-mail' },
        { text: '会话轮次与候选（Turns）', link: '/zh/reference/agent-api/conversation-turns' },
        { text: '会话上下文估算', link: '/zh/reference/agent-api/conversation-context' },
        { text: '会话事件与实时流', link: '/zh/reference/agent-api/conversation-feeds' },
        { text: '会话记忆绑定与读写', link: '/zh/reference/agent-api/conversation-memory' },
        { text: '会话历史搜索与进度', link: '/zh/reference/agent-api/conversation-history' },
        { text: '会话诊断导出', link: '/zh/reference/agent-api/conversation-export' },
        { text: '会话推理历史重放', link: '/zh/reference/agent-api/conversation-reasoning' },
        { text: '执行明细保留期', link: '/zh/reference/agent-api/execution-retention' },
        { text: '定时调度（Schedules）', link: '/zh/reference/agent-api/schedules' },
        { text: '外部触发与外发信箱（Outbox）', link: '/zh/reference/agent-api/triggers-and-outbox' },
        { text: '工作区（Workspaces）', link: '/zh/reference/agent-api/workspaces' },
        { text: '键值存储（Store entries）', link: '/zh/reference/agent-api/store-entries' },
        { text: '直接模型请求（InferenceRequests）', link: '/zh/reference/agent-api/inference-requests' },
        { text: '文件上传（Uploads）', link: '/zh/reference/agent-api/uploads' },
        { text: '模型与供应商发现', link: '/zh/reference/agent-api/models' },
        { text: '执行器宣告（Executor）', link: '/zh/reference/agent-api/executor' },
        { text: '执行器收件箱（Executor inbox）', link: '/zh/reference/agent-api/executor-inbox' },
        { text: '任务级子操作（Executor operations）', link: '/zh/reference/agent-api/executor-operations' },
        { text: '任务实时信令（Task realtime）', link: '/zh/reference/agent-api/task-realtime' },
        { text: '渠道发言人（Ingress speakers）', link: '/zh/reference/agent-api/ingress' },
      ],
    },
    {
      text: 'Platform API v1',
      collapsed: true,
      items: [
        { text: '通用契约', link: '/zh/reference/platform-api' },
        { text: '登录会话（Session）', link: '/zh/reference/platform-api/session' },
        { text: '个人资料（Profile）', link: '/zh/reference/platform-api/profile' },
        { text: '人类画像（Persona）', link: '/zh/reference/platform-api/persona' },
        { text: '个人 Agent 管理', link: '/zh/reference/platform-api/agents' },
        { text: 'Agent API 密钥', link: '/zh/reference/platform-api/agent-api-keys' },
        { text: '受管 Runners', link: '/zh/reference/platform-api/runners' },
        { text: '人类托管 MCP 连接', link: '/zh/reference/platform-api/mcp-connections' },
        { text: '管理员：用户管理', link: '/zh/reference/platform-api/admin-users' },
        { text: '管理员：系统升级', link: '/zh/reference/platform-api/admin-deployment' },
        { text: '管理员：模型与供应商', link: '/zh/reference/platform-api/admin-models' },
        { text: '管理员：保留期设置', link: '/zh/reference/platform-api/retention' },
        { text: '管理员：全局模型用量', link: '/zh/reference/platform-api/admin-model-usage' },
        { text: '供应商订阅 OAuth 授权', link: '/zh/reference/platform-api/provider-authorization' },
      ],
    },
    {
      text: 'OAuth 授权',
      collapsed: true,
      items: [
        { text: '概览', link: '/zh/reference/oauth' },
        { text: '应用登录（Application login）', link: '/zh/reference/oauth/application-login' },
        { text: '设备码流程（Device flow）', link: '/zh/reference/oauth/device-flow' },
      ],
    },
  ]
}

// LLM readers get what the reference vendors publish: an index at /llms.txt,
// the whole technical manual at /llms-full.txt, and each Markdown page at its
// source .md path. Custom marketing Vue shell pages (`layout: page`) are omitted
// from /llms-full.txt so the exported corpus stays pure Markdown documentation.
async function writeLlmExports(site: SiteConfig) {
  const pages = site.pages.filter((page) => !page.startsWith('zh/')).sort()
  const index: string[] = []
  const full: string[] = []

  for (const page of pages) {
    const source = await readFile(join(site.srcDir, page), 'utf8')
    const { body, data } = splitFrontmatter(source)
    if (data.layout === 'page') continue

    const cleanBody = body.replace(/<DocsHub[^>]*\/>\s*/g, '').trim()
    const route = '/' + page.replace(/(^|\/)index\.md$/, '$1').replace(/\.md$/, '')
    const pageTitle = data.title ?? cleanBody.match(/^#\s+(.+)$/m)?.[1] ?? route
    const pageDescription = data.description ?? firstParagraph(cleanBody)

    const target = join(site.outDir, page)
    await mkdir(dirname(target), { recursive: true })
    await writeFile(target, cleanBody + '\n')

    index.push(`- [${pageTitle}](/${page})${pageDescription ? `: ${pageDescription}` : ''}`)
    if (cleanBody) {
      full.push(`<!-- ${route} -->\n\n${cleanBody}`)
    }
  }

  const header = `# ${title}\n\n> ${description}\n\nEvery documentation page is available as Markdown at the links below. Directory home pages use \`index.md\`. The complete technical manual is at /llms-full.txt.\n\n## Pages\n\n`
  await writeFile(join(site.outDir, 'llms.txt'), header + index.join('\n') + '\n')
  await writeFile(join(site.outDir, 'llms-full.txt'), full.join('\n\n---\n\n') + '\n')
}

function splitFrontmatter(source: string): { body: string; data: Record<string, string> } {
  const match = source.match(/^---\n([\s\S]*?)\n---\n/)
  if (!match) return { body: source, data: {} }
  const data: Record<string, string> = {}
  for (const line of match[1].split('\n')) {
    const field = line.match(/^(title|description|layout):\s*(.+)$/)
    if (field) data[field[1]] = field[2].trim().replace(/^['"]|['"]$/g, '')
  }
  return { body: source.slice(match[0].length), data }
}

function firstParagraph(body: string): string {
  const paragraph = body
    .split(/\n\s*\n/)
    .map((block) => block.trim())
    .find((block) => block && !/^(#|\||-|\*|:::|```|<|\d+\.)/.test(block))
  if (!paragraph) return ''
  const text = paragraph
    .replace(/\s+/g, ' ')
    .replace(/\[([^\]]+)\]\([^)]*\)/g, '$1')
    .replace(/[`*_]/g, '')
  return text.length > 200 ? `${text.slice(0, 197).trimEnd()}…` : text
}
