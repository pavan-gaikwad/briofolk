import { Controller } from "@hotwired/stimulus"

// @impl PROJECT_WORK.structure

export default class extends Controller {
  static targets = ["dialog", "frame", "saveButton", "saveState"]

  connect() {
    if (!this.dialogTarget.open && this.frameTarget.querySelector("#task-overview")) this.dialogTarget.showModal()
  }

  open(event) {
    if (event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return
    const link = event.currentTarget
    this.openSection = link.hash.slice(1)
    this.submittedForm = null
    this.saving = false
    this.saveButtonTarget.disabled = true
    this.saveStateTarget.textContent = ""
    this.taskRowId = link.closest(".editor-task")?.id || null
    this.returnFocusId = link.id || null
    this.frameTarget.removeAttribute("src")
    this.frameTarget.innerHTML = '<p class="panel-loading" role="status">Loading…</p>'
    this.dialogTarget.showModal()
    this.dialogTarget.scrollTop = 0
  }

  failed(event) {
    event.preventDefault()
    const message = document.createElement("p")
    message.className = "panel-message overdue"
    message.setAttribute("role", "alert")
    message.textContent = "Could not load this task. Your edits are still here."
    this.frameTarget.prepend(message)
    this.saving = false
    this.changed()
  }

  loaded() {
    if (!this.dialogTarget.open && this.frameTarget.querySelector("#task-overview")) this.dialogTarget.showModal()
    this.saving = false
    this.resizeTitle()
    this.changed()
    const error = this.frameTarget.querySelector('[role="alert"]:not([hidden])')
    if (error) error.focus()
    else if (this.openSection) this.jumpTo(this.openSection)
    else if (this.submittedForm?.dataset.panelForm === "comment") {
      this.jumpTo("task-comments-heading")
      this.frameTarget.querySelector("#comment_body")?.focus({ preventScroll: true })
    } else if (this.submittedForm?.dataset.panelForm === "attachments") this.jumpTo("task-attachments-heading")
    else if (this.scrollPosition !== undefined) this.dialogTarget.scrollTop = this.scrollPosition
    this.scrollPosition = undefined
    this.openSection = null
    if (this.pendingDetails && !error) {
      this.pendingDetails = false
      this.frameTarget.querySelector('[data-panel-form="details"]')?.requestSubmit()
    }
  }

  changed() {
    const form = this.frameTarget.querySelector('[data-panel-form="details"]')
    const dirty = form && this.dirty(form)
    this.saveButtonTarget.disabled = this.saving || !dirty
    if (this.saving) return
    const saved = this.frameTarget.querySelector("[data-saved-message]")?.dataset.savedMessage || ""
    const message = dirty ? "" : saved
    if (this.saveStateTarget.textContent !== message) this.saveStateTarget.textContent = message
  }

  autosave(event) {
    this.changed()
    const form = event.target.closest('[data-panel-form="details"]')
    if (!form) return
    clearTimeout(this.autosaveTimer)
    this.autosaveTimer = setTimeout(() => {
      if (!event.target.matches("select, input[type=date]") && form.contains(document.activeElement) && document.activeElement.closest(".mention-field")) return
      if (!this.saving && form.isConnected && this.dirty(form) && form.reportValidity()) form.requestSubmit()
    }, event.target.matches("select, input[type=date]") ? 0 : 350)
  }

  disconnect() { clearTimeout(this.autosaveTimer) }

  finished() {
    this.saving = false
    this.changed()
  }

  resizeTitle() {
    const title = this.frameTarget.querySelector(".panel-task-title")
    if (!title) return
    title.style.height = "auto"
    title.style.height = `${title.scrollHeight}px`
  }

  jump(event) {
    this.jumpTo(event.currentTarget.dataset.section)
  }

  jumpTo(id) {
    const section = this.frameTarget.querySelector(`#${id}`)
    section?.scrollIntoView({ block: "start" })
    section?.focus({ preventScroll: true })
  }

  shortcut(event) {
    if (!event.isComposing && event.key === "Enter" && (event.metaKey || event.ctrlKey || event.target.classList.contains("panel-task-title")) && event.target.form) {
      event.preventDefault()
      if (!this.saving) event.target.form.requestSubmit()
    }
  }

  close() {
    if (this.canClose()) this.dialogTarget.close()
  }

  cancel(event) {
    if (!this.canClose()) event.preventDefault()
  }

  submitting(event) {
    this.submittedForm = event.target
    this.submittedValues = new URLSearchParams(new FormData(event.target)).toString()
    this.saving = true
    this.saveButtonTarget.disabled = true
    this.saveStateTarget.textContent = event.target.dataset.panelForm === "comment" ? "Posting…" : "Saving…"
  }

  dirty(form) {
    return Array.from(form.querySelectorAll("input:not([type=hidden]):not([type=submit]), textarea, select")).some(input => {
      if (input.type === "file") return input.files.length > 0
      if (input.tagName === "SELECT") return input.value !== (Array.from(input.options).find(option => option.defaultSelected) || input.options[0])?.value
      return input.value !== input.defaultValue
    })
  }

  preserveDrafts(event) {
    this.scrollPosition = this.dialogTarget.scrollTop
    const next = event.detail.newFrame
    const saved = next.querySelector("[data-saved-message]")?.dataset.savedMessage
    const messages = { details: "Task saved.", comment: "Comment posted.", attachments: "Files and links attached.", subtask: "Checklist saved." }
    this.frameTarget.querySelectorAll("form[data-panel-form]").forEach(form => {
      const subtask = form.dataset.panelForm === "subtask"
      const submitted = messages[form.dataset.panelForm] === saved && (!subtask || form === this.submittedForm)
      if (subtask) {
        const input = form.elements["subtask[title]"]
        const savedTitle = new URLSearchParams(this.submittedValues).get("subtask[title]")
        if (submitted ? input.value !== savedTitle : this.dirty(form)) {
          const replacement = next.querySelector(`#${form.id}`)?.elements["subtask[title]"]
          if (replacement) replacement.value = input.value
        }
        return
      }
      const editedDuringSave = submitted && form.dataset.panelForm === "details" && new URLSearchParams(new FormData(form)).toString() !== this.submittedValues
      if (editedDuringSave) {
        form.querySelector('[name="task[lock_version]"]').value = next.querySelector('[name="task[lock_version]"]').value
        this.pendingDetails = true
      }
      if (this.dirty(form) && (!submitted || editedDuringSave || next.querySelector('[role="alert"]:not([hidden])'))) {
        next.querySelector(`[data-panel-form="${form.dataset.panelForm}"]`)?.replaceWith(form)
      }
    })
  }

  canClose() {
    return !this.dirty(this.frameTarget) || window.confirm("Discard unsaved changes to this task?")
  }

  closed() {
    const rowLink = this.taskRowId && document.getElementById(this.taskRowId)?.querySelector(".task-details-link")
    const homeLink = this.returnFocusId && document.getElementById(this.returnFocusId)
    const target = rowLink || homeLink
    target?.focus()
  }
}
