import { Controller } from "@hotwired/stimulus"

// Progressively formats server-rendered UTC <time datetime="..."> elements in
// the viewer's local timezone while keeping the canonical UTC timestamp in title.
export default class extends Controller {
  connect() {
    const raw = this.element.getAttribute("datetime")
    if (!raw) return

    const date = new Date(raw)
    if (Number.isNaN(date.getTime())) return

    const locale = globalThis.document?.documentElement?.lang || undefined
    const formatted = new Intl.DateTimeFormat(locale, {
      year: "numeric",
      month: "short",
      day: "numeric",
      hour: "2-digit",
      minute: "2-digit",
    }).format(date)

    if (!this.element.getAttribute("title")) {
      this.element.setAttribute("title", date.toISOString())
    }
    this.element.textContent = formatted
  }
}
