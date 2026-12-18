// @impl GUEST_COLLABORATION.sharing
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["input", "prompt", "list", "error", "progress", "bar", "status", "bytes"]

  connect() {
    this.form = this.element.closest("form")
    this.submit = event => this.send(event)
    this.form.addEventListener("submit", this.submit, true)
    this.change = () => this.validate()
    this.form.addEventListener("input", this.change)
    this.reset = () => { this.listTarget.replaceChildren(); this.progressTarget.hidden = true; this.promptTarget.hidden = false; this.inputTarget.setCustomValidity(""); this.errorTarget.hidden = true }
    this.form.addEventListener("reset", this.reset)
  }

  disconnect() {
    this.form.removeEventListener("submit", this.submit, true)
    this.form.removeEventListener("input", this.change)
    this.form.removeEventListener("reset", this.reset)
  }

  validate() {
    const files = [...this.inputTarget.files]
    const links = this.form.querySelector('[name="links"]')?.value.split(/\r?\n/).filter(line => line.trim()).length || 0
    const oversized = files.some(file => file.size > Number(this.element.dataset.maxBytes))
    const maxAttachments = Number(this.element.dataset.maxAttachments)
    const error = files.length + links > maxAttachments ? `Choose up to ${maxAttachments} files or links.` : oversized ? `Each file must be ${this.size(Number(this.element.dataset.maxBytes))} or smaller.` : ""
    this.errorTarget.textContent = error
    this.errorTarget.hidden = !error
    this.inputTarget.setCustomValidity(error)
    return !error
  }

  size(bytes) {
    return bytes >= 1048576 ? `${Math.round(bytes / 1048576 * 10) / 10} MB` : bytes >= 1024 ? `${Math.round(bytes / 1024)} KB` : `${bytes} bytes`
  }

  async send(event) {
    if (!this.validate()) {
      event.preventDefault()
      event.stopImmediatePropagation()
      this.inputTarget.reportValidity()
      return
    }
    if (!this.inputTarget.files.length || this.form.matches("[data-chat-target]")) return
    event.preventDefault()
    event.stopImmediatePropagation()
    if (this.uploading) return
    const body = new FormData(this.form, event.submitter)
    const buttons = [...this.form.querySelectorAll('[type="submit"]')].filter(button => !button.disabled)
    buttons.forEach(button => { button.disabled = true })
    try {
      const response = await this.upload(body, "text/html, application/vnd.turbo-stream.html")
      const html = await response.text()
      if (response.headers.get("Content-Type")?.includes("turbo-stream")) window.Turbo.renderStreamMessage(html)
      else {
        const frame = this.form.closest("turbo-frame")
        const next = frame && new DOMParser().parseFromString(html, "text/html").getElementById(frame.id)
        if (next) {
          frame.dispatchEvent(new CustomEvent("turbo:before-frame-render", { bubbles: true, detail: { newFrame: next } }))
          frame.replaceChildren(...next.childNodes)
          frame.dispatchEvent(new CustomEvent("turbo:frame-load", { bubbles: true }))
        } else window.Turbo.visit(response.url, { action: "replace", response: { statusCode: response.status, responseHTML: html } })
      }
    } catch (error) {
      this.errorTarget.textContent = error.message
      this.errorTarget.hidden = false
    } finally { buttons.forEach(button => { button.disabled = false }) }
  }

  upload(body, accept) {
    this.element.closest("details")?.setAttribute("open", "")
    this.uploading = true
    this.progressTarget.hidden = false
    this.barTarget.value = 0
    this.bytesTarget.textContent = ""
    this.statusTarget.textContent = "Uploading 0%…"
    return new Promise((resolve, reject) => {
      const xhr = new XMLHttpRequest()
      xhr.open(this.form.method.toUpperCase(), this.form.action)
      xhr.setRequestHeader("Accept", accept)
      const frame = this.form.closest("turbo-frame")
      if (frame) xhr.setRequestHeader("Turbo-Frame", frame.id)
      xhr.setRequestHeader("X-CSRF-Token", document.querySelector('meta[name="csrf-token"]')?.content || "")
      xhr.upload.addEventListener("progress", event => {
        if (!event.lengthComputable) return
        const percent = Math.round(event.loaded / event.total * 100)
        this.barTarget.value = percent
        this.bytesTarget.textContent = `${this.size(event.loaded)} of ${this.size(event.total)}`
        this.statusTarget.textContent = percent === 100 ? "Upload sent. Processing…" : `Uploading ${percent}%…`
      })
      xhr.onload = () => {
        const response = new Response(xhr.responseText, { status: xhr.status, headers: { "Content-Type": xhr.getResponseHeader("Content-Type") || "" } })
        Object.defineProperty(response, "url", { value: xhr.responseURL })
        Object.defineProperty(response, "redirected", { value: xhr.responseURL !== this.form.action })
        this.statusTarget.textContent = response.ok ? "Upload complete" : "Upload failed. Check the form."
        resolve(response)
      }
      xhr.onerror = xhr.onabort = () => reject(new Error("Upload interrupted. Your files are still selected; check your connection before retrying."))
      xhr.onloadend = () => { this.uploading = false }
      xhr.send(body)
    })
  }

  list() {
    const files = [...this.inputTarget.files]
    this.listTarget.replaceChildren()
    const empty = files.length === 0
    this.promptTarget.hidden = !empty
    this.listTarget.hidden = empty
    files.forEach(file => {
      const item = document.createElement("li")
      item.textContent = `${file.name} · ${this.size(file.size)}`
      this.listTarget.append(item)
    })
    this.validate()
  }

  over(event) {
    event.preventDefault()
    this.inputTarget.closest(".file-drop")?.classList.add("is-dragover")
  }

  leave() {
    this.inputTarget.closest(".file-drop")?.classList.remove("is-dragover")
  }
}
