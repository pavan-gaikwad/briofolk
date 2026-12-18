import { Controller } from "@hotwired/stimulus"

// @impl PROJECT_WORK.structure

export default class extends Controller {
  connect() {
    this.element.querySelector("input[type=checkbox]").disabled = false
  }

  save() {
    this.element.requestSubmit()
  }
}
