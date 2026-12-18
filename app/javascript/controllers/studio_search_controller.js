import { Controller } from "@hotwired/stimulus"

// @impl WORKSPACE_SEARCH.query

export default class extends Controller {
  static targets = [ "input", "panel" ]
  static values = { url: String }

  connect() {
    this.shortcut = event => {
      const typing = event.target.closest("input, textarea, select, [contenteditable=true]")
      if (((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === "k") || (event.key === "/" && !typing && !event.metaKey && !event.ctrlKey && !event.altKey)) {
        event.preventDefault()
        this.inputTarget.focus()
      }
    }
    window.addEventListener("keydown", this.shortcut)
    this.requestId = 0
    this.onDocumentClick = (event) => {
      if (!this.element.contains(event.target)) this.close()
    }
    document.addEventListener("click", this.onDocumentClick)
  }

  disconnect() {
    window.removeEventListener("keydown", this.shortcut)
    document.removeEventListener("click", this.onDocumentClick)
    clearTimeout(this.timer)
  }

  input() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.load(), 200)
  }

  keydown(event) {
    if (event.key === "Escape") this.close()
  }

  async load() {
    const query = this.inputTarget.value
    if (!query.trim()) {
      this.close()
      return
    }
    const requestId = ++this.requestId
    const url = new URL(this.urlValue, window.location.origin)
    url.searchParams.set("q", query)
    url.searchParams.set("panel", "1")
    let response
    try { response = await fetch(url, { headers: { Accept: "text/html" }, credentials: "same-origin" }) }
    catch { this.close(); return }
    if (!response.ok) { this.close(); return }
    if (requestId !== this.requestId) return
    this.panelTarget.innerHTML = await response.text()
    this.panelTarget.hidden = false
  }

  close() {
    this.requestId += 1
    this.panelTarget.hidden = true
    this.panelTarget.replaceChildren()
  }
}
