import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["drawer", "opener", "expander", "collapser"]

  connect() {
    this.desktop = window.matchMedia("(min-width: 64rem)")
    this.onBreakpoint = () => {
      if (this.desktop.matches && this.drawerTarget.open) this.closeDrawer()
    }
    this.desktop.addEventListener("change", this.onBreakpoint)
  }

  disconnect() {
    this.desktop.removeEventListener("change", this.onBreakpoint)
  }

  toggle() {
    const collapsed = this.element.classList.toggle("is-collapsed")
    document.cookie = `sidebar_collapsed=${collapsed ? "1" : "0"}; path=/; max-age=31536000; samesite=lax`
    const control = collapsed ? this.expanderTarget : this.collapserTarget
    control.focus()
  }

  openDrawer() {
    this.drawerTarget.showModal()
    this.openerTarget.setAttribute("aria-expanded", "true")
  }

  closeDrawer() {
    this.drawerTarget.close()
  }

  onClose() {
    this.openerTarget.setAttribute("aria-expanded", "false")
    if (this.desktop.matches) {
      const control = this.element.classList.contains("is-collapsed") ? this.expanderTarget : this.collapserTarget
      control.focus()
    }
  }
}
