// @impl PM_ASSISTANT.drawer
// @impl PM_ASSISTANT.stream
// @impl PM_ASSISTANT.voice
import { Controller } from "@hotwired/stimulus"

function node(tag, text) {
  const element = document.createElement(tag)
  element.textContent = text
  return element
}

async function readEvents(body, receive) {
  const reader = body.getReader()
  const decoder = new TextDecoder()
  let buffer = ""
  let terminal = false
  try {
    while (!terminal) {
      const { value, done } = await reader.read()
      buffer += decoder.decode(value, { stream: !done })
      let boundary
      while ((boundary = /\r?\n\r?\n/.exec(buffer))) {
        const lines = buffer.slice(0, boundary.index).split(/\r?\n/)
        buffer = buffer.slice(boundary.index + boundary[0].length)
        const event = lines.find(line => line.startsWith("event:"))?.slice(6).trim()
        const data = lines.filter(line => line.startsWith("data:")).map(line => line.slice(5)).join("\n")
        if (event && data) {
          receive(event, JSON.parse(data))
          if (event === "done" || event === "error") terminal = true
        }
      }
      if (done && !terminal) throw new Error("The reply was interrupted. Reopen this thread to see saved activity.")
    }
  } finally {
    reader.releaseLock()
  }
}

export default class extends Controller {
  static targets = ["usage", "focus", "threads", "fresh", "log", "status", "card", "prompt", "mic", "send"]

  connect() {
    this.sync()
  }

  disconnect() {
    this.stopAudio()
    this.request?.abort()
    this.loaded = false
  }

  sync() {
    const bridge = document.querySelector("#pm-assistant-page-context")
    if (!bridge) return
    const newPage = bridge !== this.bridge
    this.bridge = bridge
    const changed = this.pageData?.studioId !== bridge.dataset.studioId
    this.pageData = { ...bridge.dataset }
    const task = document.querySelector("dialog.task-panel[open] [data-focus-task-id]")
    if (task) Object.assign(this.pageData, task.dataset)
    if (changed) {
      this.request?.abort()
      this.request = null
      this.busy = false
      this.stopAudio()
      this.loaded = false
      this.threadsTarget.replaceChildren(new Option("New conversation", ""))
      this.newThread()
    }
    const page = [location.pathname, location.search, this.pageData.focusTaskId].join("|")
    if (page !== this.page || changed) this.focusCleared = false
    this.page = page
    this.updateFocus()
    if (newPage) this.usage({ used: this.pageData.usageUsed, limit: this.pageData.usageLimit })
    if (!this.element.hidden) {
      this.modal.showModal()
      if (!this.element.contains(document.activeElement)) this.promptTarget.focus()
      if (!this.loaded && !this.busy) this.loadRecent()
    }
  }

  updateFocus() {
    const labels = ["Project", "Task", "BoardPost"].map(key => this.pageData["focus" + key + "Label"]).filter(Boolean)
    this.focusTarget.hidden = this.focusCleared || !labels.length
    this.focusTarget.firstElementChild.textContent = "Focused: " + labels.join(" · ")
  }

  clearFocus() {
    this.focusCleared = true
    this.updateFocus()
    this.promptTarget.focus()
  }

  launch(event) {
    const trigger = event.target.closest?.("[data-pm-launch]")
    if (trigger) this.open(trigger)
  }

  open(trigger) {
    const popover = trigger?.closest("[popover]")
    this.opener = popover ? document.querySelector(".mobile-quick-trigger") : trigger
    popover?.hidePopover()
    this.sync()
    this.element.hidden = false
    this.modal.showModal()
    this.promptTarget.focus()
    if (!this.loaded && !this.busy) this.loadRecent()
  }

  get modal() { return this.element.parentElement }

  close() {
    this.stopAudio()
    this.element.hidden = true
    this.modal.close()
    const opener = this.opener?.isConnected ? this.opener : document.querySelector("[data-pm-launch]")
    opener?.focus()
    if (document.activeElement === document.body) document.querySelector(".mobile-quick-trigger")?.focus()
  }

  backdrop(event) {
    if (event.target === this.element) this.close()
  }

  shortcut(event) {
    if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === "j") {
      event.preventDefault()
      if (!event.repeat) this.element.hidden ? this.open(document.activeElement) : this.close()
    } else if (!this.element.hidden && event.key === "Escape") {
      event.preventDefault()
      this.close()
    } else if (!this.element.hidden && event.key === "Tab") {
      const controls = [...this.element.querySelectorAll("button,select,textarea,summary,a[href]")].filter(el => !el.disabled && el.getClientRects().length)
      const edge = event.shiftKey ? controls[0] : controls.at(-1)
      if (document.activeElement === edge) {
        event.preventDefault()
        const next = event.shiftKey ? controls.at(-1) : controls[0]
        next.focus()
      }
    }
  }

  usage(data) {
    if (data) this.usageTarget.textContent = data.used + " / " + data.limit + " turns"
  }

  status(message, error = false) {
    this.statusTarget.textContent = message
    this.statusTarget.classList.toggle("pm-error", error)
  }

  controls() {
    const locked = !!(this.busy || this.audio)
    this.freshTarget.disabled = this.threadsTarget.disabled = locked
    this.sendTarget.disabled = locked || !!this.card
    this.micTarget.disabled = !!(this.busy || this.card || (this.audio && !this.recorder))
    for (const button of this.cardTarget.querySelectorAll("button")) button.disabled = !!this.busy
  }

  async operation(work) {
    if (this.busy) return
    const request = new AbortController()
    this.request = request
    this.busy = true
    this.controls()
    try {
      await work(request.signal)
    } catch (error) {
      if (!request.signal.aborted) this.status(error.message || "The assistant could not finish this request.", true)
    } finally {
      if (this.request === request) {
        this.busy = false
        this.controls()
      }
    }
  }

  async fetch(url, signal, body, accept = "application/json") {
    const headers = { Accept: accept }
    const options = { signal, headers }
    if (body) {
      headers["X-CSRF-Token"] = document.querySelector('meta[name="csrf-token"]')?.content || ""
      options.method = "POST"
      if (body instanceof FormData) options.body = body
      else {
        headers["Content-Type"] = "application/json"
        options.body = JSON.stringify(body)
      }
    }
    const response = await fetch(url, options)
    if (!response.ok) {
      const data = await response.json().catch(() => ({}))
      this.usage(data.usage)
      const error = new Error(data.error || "The assistant is unavailable. Please try again.")
      error.status = response.status
      throw error
    }
    return response
  }

  loadRecent() {
    return this.operation(async signal => {
      const data = await (await this.fetch(this.pageData.threadsUrl, signal)).json()
      this.threadsTarget.replaceChildren(new Option("New conversation", ""))
      for (const thread of data.threads) this.threadsTarget.add(new Option(thread.title || "Untitled thread", thread.public_id))
      this.threadsTarget.value = this.threadId || ""
      this.usage(data.usage)
      this.loaded = true
    })
  }

  newThread() {
    this.threadId = null
    this.modality = "text"
    this.logTarget.replaceChildren()
    this.showCard(null)
    this.promptTarget.value = this.threadsTarget.value = ""
    this.status("")
  }

  switchThread() {
    const id = this.threadsTarget.value
    if (!id) return this.newThread()
    this.threadsTarget.value = this.threadId || ""
    this.operation(async signal => {
      const data = await (await this.fetch(this.pageData.threadsUrl + "/" + encodeURIComponent(id), signal)).json()
      this.newThread()
      this.restore(data)
    })
  }

  restore(data) {
    this.threadId = this.threadsTarget.value = data.public_id
    this.logTarget.replaceChildren()
    for (const message of data.display_messages) {
      this.turn(message.role, message.text)
      for (const summary of message.tool_summaries || []) this.activity(summary)
      if (message.interrupted) this.logTarget.append(node("small", "Reply interrupted"))
    }
    this.showCard(data.pending_confirmation)
    this.usage(data.usage)
    this.scroll()
  }

  turn(role, text) {
    const turn = node("article", "")
    turn.className = role === "user" ? "pm-user" : "pm-reply"
    const prose = node("p", text)
    turn.append(node("strong", role === "user" ? "You" : "PM Assistant"), prose)
    this.logTarget.append(turn)
    return prose
  }

  scroll() { this.logTarget.scrollTop = this.logTarget.scrollHeight }

  activity({ name, result, summary }, row) {
    row ||= node("details", "")
    const items = result?.items || []
    row.replaceChildren(node("summary", summary || [name.replaceAll("_", " "), items[0]?.label].filter(Boolean).join(" · ")))
    if (result?.message) row.append(node("p", result.message))
    for (const item of items) {
      const link = node("a", item.label || item.public_id)
      if (item.url?.startsWith("/") && new URL(item.url, location.href).origin === location.origin) link.href = item.url
      row.append(link)
    }
    if (!row.isConnected) this.logTarget.append(row)
    return row
  }

  showCard(card) {
    this.card = card
    this.cardTarget.hidden = !card
    if (card) {
      this.cardTarget.querySelector("strong").textContent = card.summary
      this.cardTarget.querySelector(".pm-details").replaceChildren(...Object.entries(card.details || {}).map(([key, value]) =>
        node("p", key.replaceAll("_", " ") + ": " + (value?.label || (typeof value === "object" ? JSON.stringify(value) : value)))))
    }
    this.controls()
  }

  enter(event) {
    if (event.key === "Enter" && !event.shiftKey && !event.isComposing) {
      event.preventDefault()
      if (!this.sendTarget.disabled) this.promptTarget.form.requestSubmit()
    }
  }

  submit(event) {
    event.preventDefault()
    const prompt = this.promptTarget.value.trim()
    if (!prompt || this.sendTarget.disabled) return
    const body = { prompt, modality: this.modality || "text" }
    if (this.threadId) body.thread_id = this.threadId
    if (!this.focusCleared) body.focus = {
      project_id: this.pageData.focusProjectId || undefined, task_id: this.pageData.focusTaskId || undefined,
      board_post_id: this.pageData.focusBoardPostId || undefined
    }
    this.operation(async signal => {
      this.status("Sending…")
      const response = await this.fetch(this.pageData.runsUrl, signal, body, "text/event-stream")
      this.promptTarget.value = ""
      this.turn("user", prompt)
      const prose = this.turn("assistant", "")
      let row, mutated = false
      await readEvents(response.body, (event, data) => {
        switch (event) {
          case "thread": {
            this.threadId = data.public_id
            const select = this.threadsTarget
            for (const option of [...select.options]) if (option.value === this.threadId) option.remove()
            select.add(new Option(data.title, this.threadId), 1)
            if (select.length > 11) select.remove(11)
            select.value = this.threadId
            break
          }
          case "status": this.status(data.status === "running" ? "Working…" : data.status); break
          case "text_delta": prose.append(document.createTextNode(data.delta)); break
          case "tool_start": row = this.activity(data); break
          case "tool_result": this.activity(data, row); row = null; break
          case "confirmation_required": this.showCard(data); break
          case "mutations_applied": mutated = true; break
          case "done":
          case "error":
            this.status(event === "error" ? data.message : "", event === "error")
            this.usage(data.usage)
            this.modality = "text"
            break
        }
        this.scroll()
      })
      if (mutated) this.refresh()
    })
  }

  refresh() { window.Turbo.visit(window.location.href, { action: "replace" }) }

  confirm() { this.resolveCard("confirm") }
  cancel() { this.resolveCard("cancel") }

  resolveCard(action) {
    if (!this.card) return
    this.operation(async signal => {
      const url = this.pageData.threadsUrl + "/" + encodeURIComponent(this.threadId) + "/" + action
      let data
      try {
        data = await (await this.fetch(url, signal, { token: this.card.token })).json()
      } catch (error) {
        if ([404, 422].includes(error.status)) {
          const threadUrl = this.pageData.threadsUrl + "/" + encodeURIComponent(this.threadId)
          this.restore(await (await this.fetch(threadUrl, signal)).json())
        }
        throw error
      }
      this.restore(data.thread)
      this.usage(data.usage)
      this.status(action === "cancel" ? "Cancelled." : "Confirmed.")
      this.promptTarget.focus()
      if (data.result?.mutated) this.refresh()
    })
  }

  async dictate() {
    if (this.recorder) {
      this.recorder.stop()
      this.recorder = null
      this.controls()
      return
    }
    if (this.audio || this.busy) return
    const session = new AbortController()
    this.audio = session
    this.controls()
    try {
      const mimeType = ["audio/webm", "audio/mp4"].find(type => window.MediaRecorder?.isTypeSupported(type))
      if (!mimeType || !navigator.mediaDevices?.getUserMedia) throw new Error("Voice recording is unavailable in this browser.")
      const stream = await navigator.mediaDevices.getUserMedia({ audio: true })
      if (session.signal.aborted) {
        stream.getTracks().forEach(track => track.stop())
        return
      }
      this.stream = stream
      const recorder = this.recorder = new MediaRecorder(stream, { mimeType })
      const chunks = []
      recorder.ondataavailable = event => { if (event.data.size) chunks.push(event.data) }
      const recording = new Promise((resolve, reject) => {
        recorder.onstop = resolve
        recorder.onerror = () => reject(new Error("Recording failed. Please try again."))
      })
      recorder.start()
      this.micTarget.querySelector("span").textContent = "Stop recording"
      this.status("Recording…")
      this.controls()
      await recording
      if (session.signal.aborted) return
      this.releaseTracks()
      if (!chunks.length) throw new Error("The recording was empty. Please try again.")
      this.status("Transcribing…")
      const form = new FormData()
      form.append("audio", new Blob(chunks, { type: mimeType }), "dictation." + mimeType.split("/")[1])
      const data = await (await this.fetch(this.pageData.transcribeUrl, session.signal, form)).json()
      const draft = [this.promptTarget.value.trimEnd(), data.text].filter(Boolean).join(" ")
      if (draft.length > 4000) throw new Error("Dictation exceeds 4000 characters. Shorten the draft and try again.")
      this.promptTarget.value = draft
      this.modality = "voice"
      this.status("Dictation ready to review.")
      this.promptTarget.focus()
    } catch (error) {
      if (!session.signal.aborted) this.status(error.name === "NotAllowedError" ? "Microphone access was denied." : error.message, true)
    } finally {
      if (this.audio === session) this.stopAudio(false)
    }
  }

  releaseTracks() {
    this.stream?.getTracks().forEach(track => track.stop())
    this.stream = null
  }

  stopAudio(clearStatus = true) {
    if (!this.audio) return
    this.audio.abort()
    this.audio = null
    if (this.recorder && this.recorder.state !== "inactive") this.recorder.stop()
    this.recorder = null
    this.releaseTracks()
    this.micTarget.querySelector("span").textContent = "Dictate"
    if (clearStatus) this.status("")
    this.controls()
  }
}
