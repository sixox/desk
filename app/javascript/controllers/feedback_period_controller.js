import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["list", "template", "row", "count", "ready", "add"]
  static values = { max: Number }

  connect() {
    this.nextIndex = this.rowTargets.length
    this.refresh()
  }

  appendRow(source = null) {
    if (this.rowTargets.length >= this.maxValue) return
    const index = this.nextIndex++
    const html = this.templateTarget.innerHTML.replaceAll("NEW_ROW", String(index))
    this.listTarget.insertAdjacentHTML("beforeend", html)
    const row = this.listTarget.lastElementChild
    if (source) {
      // Copy the subject, type, and relationship for faster repeated assignments.
      for (const field of ["subject", "type", "relationship"]) {
        row.querySelector(`[data-row-field="${field}"]`).value =
          source.querySelector(`[data-row-field="${field}"]`).value
      }
    }
    this.refresh()
    row.querySelector(source ? '[data-row-field="filler"]' : '[data-row-field="subject"]').focus()
  }

  addRow() { this.appendRow() }

  copyRow(event) {
    this.appendRow(event.currentTarget.closest("[data-feedback-period-target='row']"))
  }

  removeRow(event) {
    event.currentTarget.closest("[data-feedback-period-target='row']").remove()
    this.refresh()
  }

  refresh() {
    let ready = 0
    const rows = this.rowTargets
    rows.forEach((row, index) => {
      row.querySelector("[data-row-number]").textContent = String(index + 1)
      if (row.querySelector('[data-row-field="subject"]').value && row.querySelector('[data-row-field="filler"]').value) ready++
    })
    this.countTarget.textContent = rows.length
    this.readyTarget.textContent = ready
    this.addTarget.disabled = rows.length >= this.maxValue
    rows.forEach(row => {
      const copy = row.querySelector('[data-action="feedback-period#copyRow"]')
      if (copy) copy.disabled = this.addTarget.disabled
    })
  }
}
