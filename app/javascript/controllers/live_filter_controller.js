// @impl PROJECT_WORK.structure
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  connect() { this.element.classList.add("live-filter") }
  disconnect() { clearTimeout(this.timer) }
  submit() { this.element.requestSubmit() }
  search(event) { if (!event.target.matches("input[type=search], input[type=text]")) return; clearTimeout(this.timer); this.timer = setTimeout(() => this.submit(), 300) }
}
