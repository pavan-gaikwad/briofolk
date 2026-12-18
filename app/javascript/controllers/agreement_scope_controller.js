import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["mode", "row"]
  connect() { this.refresh() }
  refresh() {
    this.rowTargets.forEach(row => {
      row.querySelector(".allocation-amount").hidden = this.modeTarget.value !== "custom" || !row.querySelector('input[type="checkbox"]').checked
    })
  }
}
