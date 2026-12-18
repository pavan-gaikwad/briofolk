import { Controller } from "@hotwired/stimulus"

// @impl STUDIO_FOUNDATION.shell

export default class extends Controller {
  connect() {
    this.desktop = window.matchMedia("(min-width: 1024px)")
    this.restore = () => {
      let expanded = true
      try { expanded = localStorage.getItem("briofolk.navigation") !== "collapsed" } catch {}
      this.element.open = this.desktop.matches
      this.element.toggleAttribute("data-collapsed", this.desktop.matches && !expanded)
      this.updateDisclosure()
    }
    this.desktop.addEventListener("change", this.restore)
    this.restore()
  }

  disconnect() {
    this.desktop.removeEventListener("change", this.restore)
  }

  toggle(event) {
    if (!this.desktop.matches) return
    event.preventDefault()
    this.element.toggleAttribute("data-collapsed")
    this.remember()
  }

  updateDisclosure() {
    const expanded = this.desktop.matches ? !this.element.hasAttribute("data-collapsed") : this.element.open
    this.element.querySelector("summary").setAttribute("aria-expanded", expanded)
  }

  remember() {
    this.updateDisclosure()
    if (!this.element.open || this.element.hasAttribute("data-collapsed")) this.element.querySelector(":popover-open")?.hidePopover()
    if (!this.desktop.matches) return
    try { localStorage.setItem("briofolk.navigation", this.element.hasAttribute("data-collapsed") ? "collapsed" : "expanded") } catch {}
  }

  close() {
    if (this.element.querySelector(":popover-open")) return
    if (this.desktop.matches) {
      this.element.setAttribute("data-collapsed", "")
      this.remember()
    } else {
      this.element.open = false
    }
    this.element.querySelector("summary").focus()
  }

  dismiss(event) {
    if (!this.desktop.matches && this.element.open && !this.element.contains(event.target)) {
      this.element.open = false
    }
  }
}
