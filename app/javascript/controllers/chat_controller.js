import { Controller } from "@hotwired/stimulus"

// @impl GUEST_COLLABORATION.conversations
export default class extends Controller {
  static targets = ["feed", "form", "send", "status", "empty", "latest"]
  static values = { url: String }

  connect() {
    this.cursor = Math.max(0, ...[...this.feedTarget.querySelectorAll("[data-message-id]")].map(node => Number(node.dataset.messageId)))
    this.bottom()
    const target = [...this.feedTarget.querySelectorAll("[data-message-id]")].find(node => `#${node.id}` === location.hash)
    target?.scrollIntoView({ block: "nearest" })
    // ponytail: five-second polling suits staging; use a scoped push transport if traffic warrants it.
    this.timer = setInterval(() => this.refresh(), 5000)
  }

  disconnect() {
    clearInterval(this.timer)
    this.abort?.abort()
  }

  bottom() {
    this.feedTarget.scrollTop = this.feedTarget.scrollHeight
    this.latestTarget.hidden = true
  }

  append(html, forceBottom = false) {
    const nearBottom = this.feedTarget.scrollHeight - this.feedTarget.scrollTop - this.feedTarget.clientHeight < 80
    const fragment = document.createElement("template")
    fragment.innerHTML = html
    let added = false
    fragment.content.querySelectorAll("[data-message-id]").forEach(message => {
      if (!this.feedTarget.querySelector(`[data-message-id="${message.dataset.messageId}"]`)) {
        const next = [...this.feedTarget.querySelectorAll("[data-message-id]")].find(node => Number(node.dataset.messageId) > Number(message.dataset.messageId))
        this.feedTarget.insertBefore(message, next || null)
        added = true
      }
    })
    if (added) {
      this.emptyTarget.hidden = true
      if (nearBottom || forceBottom) this.bottom()
      else this.latestTarget.hidden = false
    }
  }

  async refresh() {
    if (document.hidden || this.loading || this.sending) return
    this.loading = true
    this.abort = new AbortController()
    try {
      const url = new URL(this.urlValue, location.origin)
      url.searchParams.set("after_id", this.cursor)
      const response = await fetch(url, { headers: { Accept: "text/html" }, signal: this.abort.signal })
      if (!response.ok || response.redirected) {
        if ([401, 403, 404].includes(response.status) || response.redirected) {
          clearInterval(this.timer)
          this.statusTarget.textContent = "Access has ended. Ask the studio for a fresh invitation."
          this.expired = true
          this.sendTarget.disabled = true
        } else this.statusTarget.textContent = "Couldn’t check for replies. Trying again shortly."
        return
      }
      const html = await response.text()
      this.append(html)
      const batch = document.createElement("template")
      batch.innerHTML = html
      this.cursor = Math.max(this.cursor, ...[...batch.content.querySelectorAll("[data-message-id]")].map(node => Number(node.dataset.messageId)))
    } catch (error) {
      if (error.name !== "AbortError") this.statusTarget.textContent = "Connection interrupted. Your draft is still here."
    } finally { this.loading = false }
  }

  fileOver(event) {
    if (!event.dataTransfer?.types.includes("Files")) return
    event.preventDefault()
    this.formTarget.querySelector("details").open = true
  }

  fileDrop(event) {
    if (!event.dataTransfer?.files.length) return
    event.preventDefault()
    this.formTarget.querySelector("details").open = true
    const input = this.formTarget.querySelector('input[type="file"]')
    input.files = event.dataTransfer.files
    input.dispatchEvent(new Event("change", { bubbles: true }))
  }

  shortcut(event) {
    if ((event.metaKey || event.ctrlKey) && event.key === "Enter" && !event.isComposing) {
      event.preventDefault()
      this.formTarget.requestSubmit()
    }
  }

  async send(event) {
    event.preventDefault()
    if (this.sending || this.sendTarget.disabled) return
    const body = new FormData(this.formTarget)
    const fields = [...this.formTarget.querySelectorAll("textarea, input, button")]
    fields.forEach(field => { field.disabled = true })
    this.sending = true
    this.sendTarget.disabled = true
    this.statusTarget.textContent = "Sending…"
    try {
      const composerElement = this.formTarget.querySelector('[data-controller~="file-composer"]')
      const composer = composerElement && this.application.getControllerForElementAndIdentifier(composerElement, "file-composer")
      const response = composer?.inputTarget.files.length ? await composer.upload(body, "application/json") : await fetch(this.formTarget.action, {
        method: "POST", body,
        headers: { Accept: "application/json", "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content || "" }
      })
      if (!response.ok || response.redirected) {
        const data = await response.json().catch(() => ({}))
        throw new Error(data.error || "Message wasn’t confirmed. Your draft is kept; check your access or connection before retrying.")
      }
      this.append((await response.json()).html, true)
      this.formTarget.reset()
      this.formTarget.querySelector("details").open = false
      this.statusTarget.textContent = "Sent"
    } catch (error) { this.statusTarget.textContent = error.message }
    finally {
      this.sending = false
      fields.forEach(field => { field.disabled = false })
      this.sendTarget.disabled = Boolean(this.expired)
      if (!this.expired) this.formTarget.querySelector("textarea").focus({ preventScroll: true })
    }
  }
}
