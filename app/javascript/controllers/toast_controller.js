import { Controller } from "@hotwired/stimulus"

// @impl STUDIO_FOUNDATION.shell
export default class extends Controller {
  static targets = ["item"]
  itemTargetConnected(item) {
    if (item.getAttribute("role") === "alert") return
    let remaining = item.querySelector("form, .toast-action") ? 7000 : 4500
    let started, timer, running = false
    const pause = () => { if (!running) return; clearTimeout(timer); remaining -= Date.now() - started; running = false }
    const resume = () => { if (running) return; running = true; started = Date.now(); timer = setTimeout(() => item.remove(), Math.max(0, remaining)) }
    item.addEventListener("mouseenter", pause)
    item.addEventListener("mouseleave", () => { if (!item.contains(document.activeElement)) resume() })
    item.addEventListener("focusin", pause)
    item.addEventListener("focusout", () => { if (!item.matches(":hover")) resume() })
    item._stopToast = () => clearTimeout(timer)
    resume()
  }
  itemTargetDisconnected(item) { item._stopToast?.() }
  dismiss(event) { event.currentTarget.closest(".toast").remove() }
  show({ detail: { message, error, undoUrl, onUndo } }) {
    const item = document.createElement("div")
    item.className = `flash toast${error ? " flash-error" : ""}`
    item.setAttribute("role", error ? "alert" : "status")
    const text = document.createElement("span")
    text.textContent = message
    item.append(text)
    if (undoUrl || onUndo) {
      const undo = document.createElement("button")
      undo.className = "button secondary toast-action"
      undo.textContent = "Undo"
      undo.addEventListener("click", async () => {
        undo.disabled = true
        try {
          const success = onUndo ? await onUndo() : (await fetch(undoUrl, { method: "POST", headers: { Accept: "application/json", "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]').content } })).ok
          if (success === false) { undo.disabled = false; return }
          item.remove()
        } catch { undo.disabled = false; this.show({ detail: { message: "Could not undo. Try again.", error: true } }) }
      })
      item.append(undo)
    }
    const close = document.createElement("button")
    close.className = "toast-dismiss"
    close.textContent = "×"
    close.setAttribute("aria-label", "Dismiss notification")
    close.addEventListener("click", () => item.remove())
    item.append(close)
    item.dataset.toastTarget = "item"
    this.element.append(item)
  }
}
