import DefaultTheme from 'vitepress/theme'
import type { Theme } from 'vitepress'
import MarketingHome from './components/MarketingHome.vue'
import ProductPage from './components/ProductPage.vue'
import UseCasesPage from './components/UseCasesPage.vue'
import ComparePage from './components/ComparePage.vue'
import EnterprisePage from './components/EnterprisePage.vue'
import DocsHub from './components/DocsHub.vue'
import './style.css'

export default {
  extends: DefaultTheme,
  enhanceApp({ app }) {
    app.component('MarketingHome', MarketingHome)
    app.component('ProductPage', ProductPage)
    app.component('UseCasesPage', UseCasesPage)
    app.component('ComparePage', ComparePage)
    app.component('EnterprisePage', EnterprisePage)
    app.component('DocsHub', DocsHub)
  },
} satisfies Theme
