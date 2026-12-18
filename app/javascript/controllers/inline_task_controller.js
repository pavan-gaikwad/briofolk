import { Controller } from "@hotwired/stimulus"
// @impl PROJECT_WORK.structure
export default class extends Controller {
  static targets = ["link", "form", "input"]
  edit() {
    this.linkTarget.hidden = true
    this.formTarget.hidden = false
    this.inputTarget.focus()
    this.inputTarget.select()
  }
  key(event) {
    if (event.key === "Escape") {
      event.preventDefault()
      this.formTarget.reset()
      this.formTarget.hidden = true
      this.linkTarget.hidden = false
      this.element.querySelector('[data-action="inline-task#edit"]').focus()
    }
  }
}
