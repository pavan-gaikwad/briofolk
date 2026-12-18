import { Controller } from "@hotwired/stimulus"

// @impl COLLABORATIVE_MENTIONS.compose
// @impl COLLABORATIVE_MENTIONS.identity
export default class extends Controller {
  static targets = ["input", "picker", "person", "selected", "empty"]

  static values = { field: { type: String, default: "body" }, assignment: Boolean }

  connect() {
    const saved = JSON.parse(this.selectedTarget.value || "[]")
    this.references = Array.isArray(saved) ? saved.filter(ref => ref.field === this.fieldValue) : []
    this.previous = this.inputTarget.value
    this.form = this.element.closest("form")
    this.assignee = this.form.querySelector('[name$="[assignee_id]"]')
    if (this.element.classList.contains("mention-field")) {
      this.backdrop = document.createElement("div")
      this.backdrop.className = "mention-backdrop"
      this.backdrop.setAttribute("aria-hidden", "true")
      this.inputTarget.before(this.backdrop)
      this.observer = new ResizeObserver(() => this.mirror())
      this.observer.observe(this.inputTarget)
    }
    this.sync()
    this.form.addEventListener("reset", this.reset = () => {
      this.references = []
      this.selectedTarget.value = "[]"
      this.previous = ""
      this.pickerTarget.hidden = true
      this.previewAssignment()
      requestAnimationFrame(() => this.mirror())
    })
  }

  disconnect() { this.form.removeEventListener("reset", this.reset); this.observer?.disconnect(); this.backdrop?.remove() }

  beforeInput() {
    this.edit = { start: this.inputTarget.selectionStart, end: this.inputTarget.selectionEnd, value: this.inputTarget.value }
  }

  reconcile() {
    const value = this.inputTarget.value
    if (value === this.previous) return
    let start = 0
    while (start < value.length && start < this.previous.length && value[start] === this.previous[start]) start++
    let oldEnd = this.previous.length, newEnd = value.length
    while (oldEnd > start && newEnd > start && this.previous[oldEnd - 1] === value[newEnd - 1]) { oldEnd--; newEnd-- }
    // Prefer the actual selection when repeated text makes the diff ambiguous.
    if (this.edit?.value === this.previous) {
      const end = value.length - (this.previous.length - this.edit.end)
      if (value.slice(0, this.edit.start) === this.previous.slice(0, this.edit.start) &&
          value.slice(end) === this.previous.slice(this.edit.end)) {
        start = this.edit.start
        oldEnd = this.edit.end
        newEnd = end
      }
    }
    this.edit = null
    this.references = this.references.filter(ref => ref.end <= start || ref.start >= oldEnd).map(ref => {
      if (ref.start >= oldEnd) return { ...ref, start: ref.start + newEnd - oldEnd, end: ref.end + newEnd - oldEnd }
      return ref
    }).filter(ref => value.slice(ref.start, ref.end) === ref.text && (ref.start === 0 || /\s/.test(value[ref.start - 1])) && !/[\p{L}\p{N}_-]/u.test(value[ref.end] || ""))
    this.previous = value
    this.sync()
  }

  // @impl COLLABORATIVE_MENTIONS.assignment
  previewAssignment() {
    if (!this.assignmentValue) return
    const first = [...this.references].sort((a, b) => a.start - b.start)[0]
    if (this.assignee) {
      this.manualAssignee = this.assignee.disabled ? this.manualAssignee : this.assignee.value
      if (!this.manualInput) {
        this.manualInput = document.createElement("input")
        this.manualInput.type = "hidden"
        this.manualInput.name = this.assignee.name
        this.form.append(this.manualInput)
      }
      this.manualInput.disabled = !first
      this.manualInput.value = this.manualAssignee ?? ""
      this.assignee.disabled = Boolean(first)
      this.assignee.value = first ? String(first.person_id) : (this.manualAssignee ?? this.assignee.value)
    }
  }

  sync() {
    const scope = this.selectedTarget.dataset.mentionReferences
    const combined = [...this.form.querySelectorAll("[data-mention-references]")].filter(input => input.dataset.mentionReferences === scope)
    const others = JSON.parse(combined[0]?.value || "[]").filter(ref => ref.field !== this.fieldValue)
    this.selectedTarget.value = JSON.stringify(this.references)
    combined.forEach(input => { input.value = JSON.stringify([...others, ...this.references]) })
    this.previewAssignment()
    this.mirror()
  }

  mirror() {
    if (!this.backdrop) return
    const input = this.inputTarget
    const style = getComputedStyle(input)
    for (const property of ["fontFamily", "fontSize", "fontWeight", "fontStyle", "fontStretch", "fontVariant", "fontFeatureSettings", "fontVariationSettings", "lineHeight", "letterSpacing", "padding", "borderWidth", "borderStyle", "boxSizing", "textAlign", "textIndent", "textTransform"]) this.backdrop.style[property] = style[property]
    Object.assign(this.backdrop.style, { left: `${input.offsetLeft}px`, top: `${input.offsetTop}px`, width: `${input.offsetWidth}px`, height: `${input.offsetHeight}px`, whiteSpace: input.tagName === "TEXTAREA" ? "pre-wrap" : "pre", overflowWrap: input.tagName === "TEXTAREA" ? "break-word" : "normal" })
    const value = input.value
    const nodes = []
    let end = 0
    for (const ref of [...this.references].sort((a, b) => a.start - b.start)) {
      nodes.push(document.createTextNode(value.slice(end, ref.start)))
      const pill = document.createElement("mark")
      pill.className = "mention-inline-pill"
      pill.textContent = value.slice(ref.start, ref.end)
      nodes.push(pill)
      end = ref.end
    }
    nodes.push(document.createTextNode(value.slice(end) + "\u200b"))
    this.backdrop.replaceChildren(...nodes)
    this.backdrop.scrollLeft = input.scrollLeft
    this.backdrop.scrollTop = input.scrollTop
  }

  open() {
    this.inputTarget.setRangeText("@", this.inputTarget.selectionStart, this.inputTarget.selectionEnd, "end")
    this.inputTarget.focus()
    this.suggest()
  }

  suggest() {
    this.reconcile()
    const before = this.inputTarget.value.slice(0, this.inputTarget.selectionStart)
    const match = before.match(/(?:^|\s)@([^@#!\n]{0,100})$/)
    this.pickerTarget.hidden = !match
    if (!match) return
    const start = before.length - match[1].length - 1
    if (this.references.some(ref => ref.start === start && before.length >= ref.end)) {
      this.pickerTarget.hidden = true
      return
    }
    this.start = start
    const prerequisite = this.form.querySelector("select[name=prerequisite], select[name=project_id]")
    const grammarProject = this.form.querySelector('input[name="project_id"]')
    const sharing = this.form.querySelector('input[type="checkbox"][name$="[visible_to_clients]"]')?.checked
    const allowed = prerequisite ? JSON.parse(prerequisite.selectedOptions[0]?.dataset.mentionPeople || "[]") : grammarProject?.value ? JSON.parse((sharing ? grammarProject.dataset.mentionPeople : grammarProject.dataset.corePeople) || "[]") : null
    const privateChoice = this.form.querySelector('[name="project[private]"]')
    const parentId = this.form.querySelector('[name="project[parent_id]"]')?.value
    const inheritedMembers = privateChoice ? JSON.parse(privateChoice.dataset.parentMembers || "{}")[parentId] : null
    const selectedMembers = [...this.form.querySelectorAll('[name="project[member_ids][]"]:checked')].map(input => input.value)
    let count = 0
    this.personTargets.forEach(button => {
      button.hidden = (button.hasAttribute("data-client-mention") && !sharing) || !button.textContent.toLowerCase().includes(match[1].toLowerCase()) ||
        (allowed && !allowed.includes(Number(button.dataset.personId))) ||
        (inheritedMembers ? !inheritedMembers.includes(button.dataset.userId) :
          (privateChoice?.checked && button.dataset.userId !== privateChoice.dataset.creator && !selectedMembers.includes(button.dataset.userId)))
      if (!button.hidden) count++
    })
    this.emptyTarget.hidden = count > 0
  }

  navigate(event) {
    if (this.pickerTarget.hidden) return
    const people = this.personTargets.filter(button => !button.hidden)
    if (event.key === "Escape") {
      event.preventDefault()
      event.stopPropagation()
      this.pickerTarget.hidden = true
      this.inputTarget.focus()
    } else if (event.key === "Enter" && event.target === this.inputTarget) {
      event.preventDefault()
      event.stopPropagation()
      people[0]?.click()
    } else if (["ArrowDown", "ArrowUp"].includes(event.key)) {
      event.preventDefault()
      const index = people.indexOf(document.activeElement)
      const next = index === -1 ? (event.key === "ArrowDown" ? 0 : people.length - 1) : index + (event.key === "ArrowDown" ? 1 : -1)
      people[(next + people.length) % people.length]?.focus()
    }
  }

  choose(event) {
    event.preventDefault()
    const { personId, personName } = event.currentTarget.dataset
    const text = `@${personName}`
    this.inputTarget.setRangeText(`${text} `, this.start, this.inputTarget.selectionStart, "end")
    this.reconcile()
    if (personId !== "all") this.references.push({ field: this.fieldValue, start: this.start, end: this.start + text.length, text, person_id: Number(personId) })
    this.sync()
    this.pickerTarget.hidden = true
    this.inputTarget.focus()
  }
}
