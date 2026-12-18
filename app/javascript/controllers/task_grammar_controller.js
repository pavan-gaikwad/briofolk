import { Controller } from "@hotwired/stimulus"
// @impl PROJECT_WORK.structure
export default class extends Controller {
  static targets = ["pills", "picker", "hint"]
  static values = { projects: Array, today: String }
  connect() {
    this.input = this.element.querySelector('[name="work_item[title]"]')
    this.project = this.element.querySelector('[name="project_id"]')
    this.date = this.element.querySelector('[name="work_item[target_on]"]')
    this.filterPeople()
  }
  filterPeople() {
    const selected = this.projectsValue.find(project => project.id === this.project?.value)
    if (this.project) {
      this.project.dataset.mentionPeople = JSON.stringify(selected?.people || [])
      this.project.dataset.corePeople = JSON.stringify(selected?.core || [])
    }
  }
  trigger(event) {
    const token = event.currentTarget.dataset.token
    this.input.focus()
    this.input.setRangeText(`${this.input.selectionStart && !/\s/.test(this.input.value[this.input.selectionStart - 1]) ? " " : ""}${token}`, this.input.selectionStart, this.input.selectionEnd, "end")
    this.input.dispatchEvent(new Event("input", { bubbles: true }))
  }
  suggest(event) {
    if (event && event.target !== this.input) return
    const before = this.input.value.slice(0, this.input.selectionStart)
    const match = before.match(/(?:^|\s)([#!])([^#!@\n]*)$/)
    if (!match) { this.pickerTarget.hidden = true; return }
    this.token = match[1]
    this.start = before.length - match[2].length - 1
    this.end = this.input.selectionStart
    this.render(match[2])
  }
  parseDate(query) {
    const today = new Date(`${this.todayValue}T12:00:00`)
    const value = query.trim().toLowerCase()
    let date = new Date(today)
    const weekdays = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
    if (value === "today") return this.todayValue
    if (["tomorrow", "tmrw"].includes(value)) date.setDate(date.getDate() + 1)
    else if (value === "next week") date.setDate(date.getDate() + 8 - (date.getDay() || 7))
    else if (/^(next )?(sun|mon|tue|wed|thu|fri|sat)(day)?$/.test(value)) {
      const offset = (weekdays.indexOf(value.replace("next ", "").slice(0, 3)) - date.getDay() + 7) % 7
      date.setDate(date.getDate() + (offset || 7) + (offset && value.startsWith("next ") ? 7 : 0))
    } else if (/^\d{4}-\d{2}-\d{2}$/.test(value)) date = new Date(`${value}T12:00:00`)
    else if (/^(\d{1,2} [a-z]{3,9}|[a-z]{3,9} \d{1,2})$/.test(value)) {
      date = new Date(`${value} ${today.getFullYear()} 12:00:00`)
      if (date < today) date.setFullYear(date.getFullYear() + 1)
    } else return null
    if (Number.isNaN(date.getTime())) return null
    return `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, "0")}-${String(date.getDate()).padStart(2, "0")}`
  }
  render(query = "") {
    this.options = this.token === "#" ? this.projectsValue.filter(project => project.title.toLowerCase().includes(query.toLowerCase())).map(project => ({ value: project.id, label: `#${project.title}` })) :
      (query ? [{ value: this.parseDate(query), label: query }] : ["Today", "Tomorrow", "fri", "Next week"].map(label => ({ value: this.parseDate(label), label: label === "fri" ? "This Friday" : label }))).filter(option => option.value)
    this.index = 0
    this.pickerTarget.replaceChildren()
    this.options.forEach((option, index) => {
      const button = document.createElement("button")
      button.type = "button"
      button.textContent = option.label
      button.addEventListener("click", () => { this.index = index; this.choose() })
      this.pickerTarget.append(button)
    })
    if (!this.options.length) this.pickerTarget.textContent = "No matching suggestions"
    this.pickerTarget.hidden = false
    this.highlight()
  }
  highlight() { [...this.pickerTarget.children].forEach((button, index) => button.setAttribute("aria-pressed", String(index === this.index))) }
  key(event) {
    if (event.defaultPrevented || this.pickerTarget.hidden) return
    if (["Enter", "Tab"].includes(event.key)) { event.preventDefault(); event.stopPropagation(); this.choose() }
    else if (["ArrowDown", "ArrowUp"].includes(event.key)) {
      event.preventDefault()
      this.index = (this.index + (event.key === "ArrowDown" ? 1 : -1) + this.options.length) % this.options.length
      this.highlight()
    } else if (event.key === "Escape") { event.preventDefault(); this.pickerTarget.hidden = true; this.pending = false }
  }
  choose() {
    const option = this.options[this.index]
    if (!option) return
    if (this.start != null) {
      this.input.setRangeText("", this.start, this.end, "end")
      this.input.dispatchEvent(new Event("input", { bubbles: true }))
    }
    const field = this.token === "#" ? this.project : this.date
    field.value = option.value
    this.pillsTarget.querySelector(`[data-kind="${this.token}"]`)?.remove()
    if (this.token === "#") this.pillsTarget.querySelector('[data-action="task-grammar#clearProject"]')?.remove()
    const pill = document.createElement("button")
    pill.type = "button"
    pill.className = "grammar-pill"
    pill.dataset.kind = this.token
    const label = this.token === "!" ? new Intl.DateTimeFormat("en-GB", { day: "numeric", month: "short" }).format(new Date(`${option.value}T12:00:00`)) : option.label
    const chip = document.createElement("span")
    chip.className = "grammar-pill-chip"
    chip.textContent = `${label} ×`
    pill.append(chip)
    pill.addEventListener("click", () => { field.value = ""; pill.remove(); this.filterPeople() })
    this.pillsTarget.append(pill)
    this.filterPeople()
    this.pickerTarget.hidden = true
    this.hintTarget.textContent = ""
    this.element.querySelectorAll(".mention-picker").forEach(picker => { picker.hidden = true })
    this.input.focus()
    if (this.pending) { this.pending = false; this.element.requestSubmit() }
  }
  clearProject(event) { this.project.value = ""; event.currentTarget.remove(); this.filterPeople() }
  submit(event) {
    if (!this.project || this.project.value) return
    event.preventDefault()
    event.stopImmediatePropagation()
    this.pending = true
    this.token = "#"
    this.start = null
    this.render()
    this.hintTarget.textContent = `Choose a #project (press Enter for ${this.projectsValue[0]?.title || "a project"})`
    this.input.focus()
  }
}
