import { Controller } from "@hotwired/stimulus"

// @impl PROJECT_WORK.structure

export default class extends Controller {
  static targets = ["content", "status", "failures", "savedRow"]

  connect() {
    this.onMove = event => this.drag(event)
    this.onUp = event => this.drop(event)
    this.onCancel = () => this.cancelDrag()
    window.addEventListener("pointermove", this.onMove)
    window.addEventListener("pointerup", this.onUp)
    window.addEventListener("pointercancel", this.onCancel)
  }

  disconnect() {
    window.removeEventListener("pointermove", this.onMove)
    window.removeEventListener("pointerup", this.onUp)
    window.removeEventListener("pointercancel", this.onCancel)
    this.cancelDrag()
  }

  savedRowTargetConnected(row) {
    const origin = row.closest(".task-list-group")
    const group = this.element.querySelector(`.task-list-group[data-phase-id="${row.dataset.phaseId}"]`)
    if (!group) return
    const list = group.querySelector(".editor-task-list")
    const before = [...list.children].find(item => item.dataset.order > row.dataset.order) || null
    if (row.parentElement !== list || row.nextElementSibling !== before) list.insertBefore(row, before)
    for (const section of new Set([origin, group])) {
      const tasks = section.querySelectorAll(".editor-task")
      const closed = section.querySelectorAll('.editor-task:is([data-state="done"], [data-state="not_doing"])')
      section.querySelector(".list-count").textContent = tasks.length ? `${closed.length}/${tasks.length} done` : "0 tasks"
    }
    this.applyFilter()
  }

  pickDate(event) {
    const input = event.currentTarget.querySelector('input[type="date"]')
    if (!input || input.disabled || typeof input.showPicker !== "function") return
    event.preventDefault()
    input.focus({ preventScroll: true })
    try {
      input.showPicker()
    } catch {
      // The picker is already open, or this browser rejected the call.
    }
  }

  autosave(event) {
    if (event.target.classList.contains("task-title")) return
    event.target.form.requestSubmit()
  }

  toggle(event) {
    const form = event.currentTarget.closest(".editor-task").querySelector("form")
    const select = form.querySelector('[name="work_item[status]"]')
    select.value = ["done", "not_doing"].includes(select.value) ? "todo" : "done"
    form.requestSubmit()
  }

  filter(event) {
    this.filterValue = event.currentTarget.dataset.filter
    this.applyFilter()
  }

  applyFilter() {
    this.element.querySelectorAll(".editor-task").forEach(row => {
      const closed = ["done", "not_doing"].includes(row.dataset.state)
      row.hidden = this.filterValue === "completed" ? !closed : this.filterValue === "incomplete" && closed
    })
    this.element.querySelectorAll("[data-filter]").forEach(button => button.setAttribute("aria-pressed", String(button.dataset.filter === (this.filterValue || "all"))))
  }

  titleKey(event) {
    if (event.defaultPrevented) return
    if (event.key === "Backspace" && !event.target.value) {
      event.preventDefault()
      const row = event.target.closest(".editor-task")
      const adjacent = row.previousElementSibling || row.nextElementSibling
      this.remove({ currentTarget: row })
      adjacent?.querySelector(".task-title")?.focus()
    } else if (event.key === "Enter") {
      event.preventDefault()
      event.target.form.requestSubmit()
      event.target.closest(".task-list-group")?.querySelector(".editor-add-task input[type=text]")?.focus()
    }
  }

  remove(event) {
    const button = event.currentTarget
    const url = button.dataset.deleteUrl
    this.request(url, "DELETE", new FormData(), null).then(success => {
      if (success) window.dispatchEvent(new CustomEvent("toast:show", { detail: {
        message: "Task deleted.", onUndo: () => this.request(url + "/restore", "POST", new FormData(), null)
      } }))
    })
  }

  editTitle(event) {
    const input = event.currentTarget.closest(".editor-task").querySelector(".task-title")
    input.focus()
    input.select()
  }

  save(event) {
    event.preventDefault()
    const form = event.target
    if (!form.reportValidity()) return
    const data = new FormData(form)
    const method = data.get("_method") || form.method
    this.request(form.action, method, data, form.dataset.focusKey)
    if (form.dataset.focusKey?.startsWith("new-")) {
      form.reset()
      form.querySelector('input[type="text"]')?.focus()
    }
  }

  request(url, method, body, focusKey, taskId) {
    this.queue = (this.queue || Promise.resolve()).then(() => this.performRequest(url, method, body, focusKey, taskId))
    return this.queue
  }

  async performRequest(url, method, body, focusKey, taskId) {
    const liveForm = this.element.querySelector(`[data-focus-key="${focusKey}"]`)
    const version = liveForm?.querySelector('[name="work_item[lock_version]"]')
    if (version) body.set("work_item[lock_version]", version.value)
    this.busy = true
    this.statusTarget.textContent = "Saving…"
    try {
      const response = await fetch(url, {
        method: method.toUpperCase(), body,
        headers: { Accept: "application/json", "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content || "" }
      })
      const result = await response.json().catch(() => ({}))
      if (!response.ok) throw new Error(result.error || "Could not save. Your changes are still here. Reload to check the latest work before retrying.")
      if (!this.element.isConnected) return false
      const active = document.activeElement
      const activeId = active?.id
      const selection = active?.selectionStart
      const drafts = [...this.element.querySelectorAll('form[data-focus-key]')].flatMap(form => {
        const input = form.querySelector('input[type="text"]')
        if (!input) return []
        const sent = form.dataset.focusKey === focusKey && !focusKey.startsWith("new-")
        const baseline = sent ? body.get("work_item[title]") : input.defaultValue
        return input.value !== baseline ? [[form.dataset.focusKey, input.value, form.querySelector("[data-mention-references]")?.value]] : []
      })
      const collapsed = new Set([...this.element.querySelectorAll(".task-list-group:not([open])")].map(group => group.dataset.phaseId))
      this.contentTarget.outerHTML = result.html
      this.element.querySelectorAll(".task-list-group").forEach(group => { group.open = !collapsed.has(group.dataset.phaseId) })
      drafts.forEach(([key, value, references]) => {
        const input = this.element.querySelector(`[data-focus-key="${key}"] input[type="text"]`)
        if (input) {
          input.value = value
          const metadata = input.form.querySelector("[data-mention-references]")
          if (metadata && references) metadata.value = references
        }
      })
      this.applyFilter()
      const focus = taskId
        ? this.element.querySelector(`[data-task-id="${taskId}"] .task-grip`)
        : (activeId ? document.getElementById(activeId) : null)
      focus?.focus({ preventScroll: true })
      if (selection != null && focus?.setSelectionRange && focus.type === "text") focus.setSelectionRange(selection, selection)
      this.statusTarget.textContent = "Saved"
      return true
    } catch (error) {
      if (this.hasFailuresTarget) {
        const retry = document.createElement("button")
        retry.type = "button"
        retry.className = "button secondary"
        retry.textContent = `Retry saving ${body.get("work_item[title]") || "change"}`
        retry.addEventListener("click", () => {
          retry.remove()
          this.request(url, method, body, focusKey, taskId)
        })
        this.failuresTarget.append(retry)
      }
      this.statusTarget.textContent = error.message === "Failed to fetch"
        ? "Connection lost. Your text is still here. Check the latest work before retrying."
        : error.message
      window.dispatchEvent(new CustomEvent("toast:show", { detail: { message: this.statusTarget.textContent, error: true } }))
      return false
    } finally {
      this.busy = false
    }
  }

  move(row, before, phaseId = row.dataset.phaseId) {
    const data = new FormData()
    data.set("phase_id", phaseId)
    data.set("before_id", before?.dataset.taskId || "")
    data.set("lock_version", row.dataset.version)
    this.request(row.dataset.moveUrl, "PATCH", data, null, row.dataset.taskId)
  }

  keyboardMove(event) {
    if (!["ArrowUp", "ArrowDown"].includes(event.key)) return
    event.preventDefault()
    this.step({ currentTarget: event.currentTarget, direction: event.key === "ArrowUp" ? "up" : "down" })
  }

  step(event) {
    const row = event.currentTarget.closest(".editor-task")
    const direction = event.direction || event.currentTarget.dataset.direction
    const rows = this.dateRows(row)
    const index = rows.indexOf(row)
    const next = direction === "up" ? rows[index - 1] : rows[index + 1]
    if (!next) return
    this.move(row, direction === "up" ? next : rows[index + 2])
  }

  dateRows(row) {
    return [...row.closest(".editor-task-list").querySelectorAll(".editor-task:not([hidden])")].filter(item => item.dataset.date === row.dataset.date)
  }

  grab(event) {
    if (event.button !== 0 || this.busy) return
    event.preventDefault()
    this.dragRow = event.currentTarget.closest(".editor-task")
    this.dragRow.classList.add("is-dragging")
    this.statusTarget.textContent = "Drag to reorder. Release to save."
  }

  drag(event) {
    if (!this.dragRow) return
    this.element.querySelectorAll(".drop-before, .drop-after").forEach(node => node.classList.remove("drop-before", "drop-after"))
    const target = document.elementFromPoint(event.clientX, event.clientY)
    const group = target?.closest(".task-list-group")
    this.destination = null
    if (!group || !this.element.contains(group)) return
    const row = target.closest(".editor-task")
    if (!row) {
      this.destination = { phaseId: group.dataset.phaseId }
      group.classList.add("drop-after")
      return
    }
    if (row.dataset.date !== this.dragRow.dataset.date) {
      this.statusTarget.textContent = "Tasks are sorted by date. Change the due date to move to another day."
      return
    }
    const rows = this.dateRows(row)
    const index = rows.indexOf(row)
    let before = event.clientY < row.getBoundingClientRect().top + row.offsetHeight / 2 ? row : rows[index + 1]
    if (before === this.dragRow) before = rows[rows.indexOf(this.dragRow) + 1]
    this.destination = { before, phaseId: group.dataset.phaseId }
    if (before) before.classList.add("drop-before")
    else row.classList.add("drop-after")
    if (event.clientY < 90) window.scrollBy(0, -18)
    else if (event.clientY > window.innerHeight - 90) window.scrollBy(0, 18)
  }

  drop() {
    const row = this.dragRow
    const destination = this.destination
    this.cancelDrag()
    if (!row || !destination) return
    this.move(row, destination.before, destination.phaseId)
  }

  cancelDrag() {
    this.dragRow?.classList.remove("is-dragging")
    this.element.querySelectorAll(".drop-before, .drop-after").forEach(node => node.classList.remove("drop-before", "drop-after"))
    this.dragRow = null
    this.destination = null
  }
}
