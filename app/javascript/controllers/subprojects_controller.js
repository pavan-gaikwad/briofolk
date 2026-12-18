import { Controller } from "@hotwired/stimulus"

// @impl REUSABLE_WORK.nesting
export default class extends Controller {
  static targets = ["choice", "panel", "group", "add"]

  connect() { this.toggle() }

  toggle() {
    this.panelTarget.hidden = !this.choiceTarget.checked
    this.groupTargets.forEach(group => { group.disabled = !this.choiceTarget.checked || group.hidden })
    this.addTarget.hidden = this.groupTargets.every(group => !group.hidden)
  }

  add() {
    const group = this.groupTargets.find(group => group.hidden)
    if (!group) return
    group.hidden = false
    this.toggle()
    group.querySelector("select").focus()
  }

  remove(event) {
    event.target.closest("fieldset").hidden = true
    this.toggle()
    this.addTarget.focus()
  }
}
