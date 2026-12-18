import { Controller } from "@hotwired/stimulus"

// @impl PROJECT_WORK.structure
export default class extends Controller {
  static targets = ["popover", "content"]

  connect() {
    this.reposition = event => {
      if (event.target instanceof Node && this.popoverTarget.contains(event.target)) return
      this.position()
    }
    this.onKeydown = event => {
      if (event.key === "Escape" && !event.defaultPrevented && this.popoverTarget.matches(":popover-open")) {
        if (this.popoverTarget.querySelector(".mention-picker:not([hidden])")) return
        event.preventDefault()
        this.close()
      }
    }
    window.addEventListener("resize", this.reposition)
    window.addEventListener("scroll", this.reposition, true)
    window.addEventListener("keydown", this.onKeydown)
  }

  disconnect() {
    this.request?.abort()
    window.removeEventListener("resize", this.reposition)
    window.removeEventListener("scroll", this.reposition, true)
    window.removeEventListener("keydown", this.onKeydown)
  }

  async open(event) {
    event.preventDefault()
    const trigger = event.currentTarget
    if (this.trigger === trigger && this.popoverTarget.matches(":popover-open")) return this.close()
    this.request?.abort()
    this.trigger?.setAttribute("aria-expanded", "false")
    this.trigger = trigger
    trigger.setAttribute("aria-expanded", "true")
    this.popoverTarget.setAttribute("aria-label", `Comments on ${trigger.dataset.taskTitle}`)
    this.contentTarget.innerHTML = '<p class="popover-comments-status" role="status">Loading…</p>'
    this.popoverTarget.showPopover()
    this.position()
    this.request = new AbortController()
    try {
      const response = await fetch(trigger.dataset.commentsUrl, { signal: this.request.signal })
      if (!response.ok || response.redirected) throw new Error("load")
      this.render(await response.text())
    } catch (error) {
      if (error.name !== "AbortError") this.contentTarget.innerHTML = '<div class="popover-comments-status"><p role="alert">Could not load comments.</p><button type="button" class="text-button" data-action="task-comments#close">Close</button></div>'
    }
  }

  render(html, focus = false) {
    this.contentTarget.innerHTML = html
    const total = this.contentTarget.querySelector("[data-comment-summary]").dataset.total
    document.querySelectorAll(".task-comments-trigger").forEach(button => {
      if (button.dataset.commentsTaskId !== this.trigger.dataset.commentsTaskId) return
      button.dataset.totalCount = total
      button.dataset.unreadCount = "0"
      button.classList.remove("has-unread", "has-comments", "is-unset", "is-empty")
      button.classList.add(...(Number(total) ? ["has-comments"] : ["is-unset", "is-empty"]))
      button.setAttribute("aria-label", `Comments on ${button.dataset.taskTitle} (${total})`)
      const count = button.querySelector("[data-comment-count]")
      count.textContent = total
      count.hidden = Number(total) === 0
    })
    const input = this.contentTarget.querySelector("textarea")
    if (input?.value) this.resizeInput(input)
    this.position()
    const list = this.contentTarget.querySelector(".popover-comment-list")
    if (list) list.scrollTop = list.scrollHeight
    if (focus || Number(total) === 0 || (window.matchMedia("(hover: hover) and (pointer: fine)").matches && !navigator.maxTouchPoints)) {
      input?.focus({ preventScroll: true })
    }
  }

  async post(event) {
    event.preventDefault()
    const form = event.target
    if (this.posting || !form.reportValidity()) return
    this.posting = true
    const submit = form.querySelector('[type="submit"]')
    submit.disabled = true
    try {
      const response = await fetch(form.action, {
        method: "POST", body: new FormData(form),
        headers: { "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content || "" }
      })
      if (response.redirected || (!response.ok && response.status !== 422)) throw new Error("post")
      const html = await response.text()
      // A response for a previous task must not replace a newly opened thread.
      if (this.contentTarget.contains(form)) this.render(html, true)
    } catch {
      if (!this.contentTarget.querySelector(".popover-comment-error")) {
        const error = document.createElement("p")
        error.className = "popover-comment-error"
        error.setAttribute("role", "alert")
        error.textContent = "Could not post. Your comment is still here. Try again."
        form.before(error)
      }
    } finally {
      this.posting = false
      submit.disabled = false
    }
  }

  autogrow(event) {
    this.resizeInput(event.target)
    this.position()
  }

  resizeInput(input) {
    input.style.height = "auto"
    input.style.height = `${Math.min(input.scrollHeight, 120)}px`
  }

  shortcut(event) {
    if (event.key === "Enter" && !event.shiftKey && !event.isComposing && event.target.tagName === "TEXTAREA" && event.target.form) {
      const picker = event.target.closest(".mention-field")?.querySelector(".mention-picker")
      if (picker && !picker.hidden) return
      event.preventDefault()
      if (event.target.value.trim()) event.target.form.requestSubmit()
    }
  }

  position() {
    if (!this.trigger || !this.popoverTarget.matches(":popover-open")) return
    const rect = this.trigger.getBoundingClientRect()
    const popover = this.popoverTarget
    const list = popover.querySelector(".popover-comment-list")
    if (list) list.style.maxHeight = ""
    const below = window.innerHeight - rect.bottom - 18
    const above = rect.top - 18
    const height = popover.offsetHeight
    const useBelow = height <= below || (height > above && below >= above)
    const available = useBelow ? below : above
    if (list && height > available) list.style.maxHeight = `${Math.max(0, available - (height - list.offsetHeight))}px`
    const top = useBelow ? rect.bottom + 6 : rect.top - popover.offsetHeight - 6
    popover.style.top = `${Math.max(12, top)}px`
    popover.style.left = `${Math.max(12, Math.min(rect.left, window.innerWidth - popover.offsetWidth - 12))}px`
  }

  close() {
    this.popoverTarget.hidePopover()
    this.trigger?.focus({ preventScroll: true })
  }

  toggled(event) {
    if (event.newState === "closed") {
      this.request?.abort()
      this.trigger?.setAttribute("aria-expanded", "false")
    }
  }
}
