// @impl PROJECT_WORK.layout
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { url: String }
  static targets = ["status", "layout"]

  closeOptions(event) {
    if (event && event.newState !== "open") return
    document.querySelector(".project-options")?.removeAttribute("open")
  }

  requestArrange(event) {
    window.dispatchEvent(new CustomEvent("arrange-project-layout", { detail: { trigger: event.currentTarget } }))
  }

  arrange(event) {
    this.closeOptions()
    const active = this.element.classList.toggle("layout-arranging")
    const trigger = event.detail?.trigger || event.currentTarget
    trigger.setAttribute("aria-pressed", active)
    if (active) {
      const activity = this.element.querySelector(":scope > .project-activity")
      if (activity) this.element.querySelector(".project-overview").append(activity)
    }
  }

  up(event) { this.move(event, -1) }
  down(event) { this.move(event, 1) }
  move(event, direction) {
    const row = event.currentTarget.closest("li")
    const sibling = direction < 0 ? row.previousElementSibling : row.nextElementSibling
    if (!sibling || sibling.dataset.layoutKey === "home") return
    if (direction < 0) sibling.before(row)
    else sibling.after(row)
    event.currentTarget.focus()
  }

  start(event) {
    const row = event.currentTarget
    if (row.dataset.layoutKey === "home") return event.preventDefault()
    this.dragged = row
    event.dataTransfer.setData("text/plain", row.dataset.layoutKey)
    event.dataTransfer.effectAllowed = "move"
  }
  allowDrop(event) { event.preventDefault() }
  dragEnd() { this.dragged?.classList.remove("is-dragging"); this.dragged = null }
  drop(event) {
    event.preventDefault()
    const target = event.currentTarget
    if (!this.dragged || target === this.dragged || target.dataset.layoutKey === "home" || target.parentElement !== this.dragged.parentElement) return
    target.before(this.dragged)
  }

  sync(event) {
    for (const list of this.element.querySelectorAll("[data-layout-kind]")) {
      for (const row of event.detail.layout[list.dataset.layoutKind]) {
        const element = list.querySelector(`[data-layout-key="${row.key}"]`)
        if (element) list.append(element)
      }
    }
  }

  panelLayout() {
    return Object.fromEntries(Array.from(this.element.querySelectorAll("[data-layout-kind]")).map(list => [list.dataset.layoutKind,
      Array.from(list.children).map(row => ({ key: row.dataset.layoutKey, visible: row.querySelector("input").checked,
        ...(list.dataset.layoutKind === "cards" ? { span: row.querySelector("select").value } : {}) }))]))
  }
  savePanel() { this.persist(this.panelLayout(), true) }
  reset() { this.persist(null, true, true) }

  canvasStart(event) {
    this.dragged = event.currentTarget.closest("[data-layout-card]")
    this.dragged.classList.add("is-dragging")
    event.dataTransfer.setData("text/plain", this.dragged.dataset.layoutCard)
    event.dataTransfer.effectAllowed = "move"
  }
  canvasDrop(event) {
    event.preventDefault()
    const target = event.currentTarget
    if (!this.dragged || target === this.dragged || target.parentElement !== this.dragged.parentElement) return
    target.before(this.dragged)
    this.saveCanvas()
  }
  canvasKey(event) {
    if (!["ArrowUp", "ArrowDown"].includes(event.key)) return
    event.preventDefault()
    const card = event.currentTarget.closest("[data-layout-card]")
    const sibling = event.key === "ArrowUp" ? card.previousElementSibling : card.nextElementSibling
    if (!sibling) return
    if (event.key === "ArrowUp") sibling.before(card)
    else sibling.after(card)
    event.currentTarget.focus()
    this.saveCanvas()
  }
  saveCanvas() {
    const layout = JSON.parse(this.layoutTarget.textContent)
    const keys = Array.from(this.element.querySelectorAll(".project-overview > [data-layout-card]")).map(card => card.dataset.layoutCard)
    const visible = keys.map(key => layout.cards.find(row => row.key === key))
    let index = 0
    layout.cards = layout.cards.map(row => keys.includes(row.key) ? visible[index++] : row)
    this.persist(layout)
  }
  async persist(layout, reload = false, reset = false) {
    if (this.saving) {
      this.pending = [layout, reload, reset]
      return
    }
    this.saving = true
    this.statusTarget.textContent = "Saving…"
    try {
      const response = await fetch(this.urlValue, { method: "PATCH", headers: { "Content-Type": "application/json", Accept: "application/json",
        "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content || "" }, body: JSON.stringify({ layout, reset: reset ? "true" : "false" }) })
      if (!response.ok) throw new Error("Save failed")
      const result = await response.json()
      if (this.hasLayoutTarget) this.layoutTarget.textContent = JSON.stringify(result.layout)
      window.dispatchEvent(new CustomEvent("project-layout:saved", { detail: result }))
      this.statusTarget.textContent = "Layout saved."
      if (reload) window.location.reload()
    } catch {
      this.statusTarget.textContent = "Could not save layout. Reload and try again."
    } finally {
      this.saving = false
      if (this.pending) {
        const pending = this.pending
        this.pending = null
        this.persist(...pending)
      }
    }
  }
}
