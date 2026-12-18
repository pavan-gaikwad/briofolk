import { Controller } from "@hotwired/stimulus"
// @impl STUDIO_FOUNDATION.shell
export default class extends Controller {
  static targets = ["input", "item"]
  filter() {
    const query = this.inputTarget.value.trim().toLowerCase()
    this.itemTargets.forEach(item => { item.hidden = !item.dataset.search.includes(query) })
  }
}
