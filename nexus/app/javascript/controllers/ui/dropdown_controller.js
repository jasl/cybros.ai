import { Controller } from "@hotwired/stimulus"

// Adds viewport-aware positioning and dismissal to native disclosures.
export default class extends Controller {
  position() {
    const panel = this.element.querySelector(":scope > .dropdown-panel")
    if (!panel || !this.element.open || !this.element.getClientRects().length) {
      return
    }

    const viewport = document.documentElement
    const gutter = 8
    const gap = 8
    panel.style.removeProperty("max-block-size")
    panel.style.removeProperty("--dropdown-offset")

    const anchor = this.element.querySelector("summary").getBoundingClientRect()
    const height = panel.getBoundingClientRect().height
    const spaceAbove = anchor.top - gap - gutter
    const spaceBelow = viewport.clientHeight - anchor.bottom - gap - gutter
    let above = panel.classList.contains("menu-above")
    const preferredSpace = above ? spaceAbove : spaceBelow
    const otherSpace = above ? spaceBelow : spaceAbove
    if (preferredSpace < height && otherSpace > preferredSpace) {
      above = !above
    }

    panel.dataset.placement = above ? "above" : "below"
    const availableSpace = Math.max(0, above ? spaceAbove : spaceBelow)
    if (availableSpace < height) {
      panel.style.setProperty("max-block-size", `${availableSpace}px`)
    }

    const { left, right } = panel.getBoundingClientRect()
    const rightEdge = viewport.clientWidth - gutter
    const offset = Math.max(gutter - left, Math.min(0, rightEdge - right))
    if (offset !== 0) {
      panel.style.setProperty("--dropdown-offset", `${offset}px`)
    }
  }

  close(event) {
    if (!this.element.open) {
      return
    }
    if (event.type === "click" && this.element.contains(event.target)) {
      return
    }
    const focusWasInside = this.element.contains(document.activeElement)
    this.element.open = false
    if (focusWasInside) {
      this.element.querySelector("summary")?.focus()
    }
  }
}
