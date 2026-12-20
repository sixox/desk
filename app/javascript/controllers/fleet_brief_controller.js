import { Controller } from "@hotwired/stimulus"

// The whole dashboard is server-rendered from the current authorized snapshot.
// Hover previews a stage; click locks it. All data stays inside Desk.
export default class extends Controller {
  static targets = ["button", "panel", "details", "popover", "warehouseButton"]
  static values = { initial: String }

  connect() {
    this.selected = this.initialValue || "transit"
    this.show(this.selected)
    this.closeWarehouses()
  }

  select(event) {
    this.selected = event.currentTarget.dataset.key
    this.show(this.selected)
    this.closeWarehouses()
  }

  preview(event) {
    this.show(event.currentTarget.dataset.key)
  }

  restore() {
    this.show(this.selected)
  }

  show(key) {
    const panel = this.panelTargets.find(item => item.dataset.key === key)
    if (!panel) return
    const stage = key.startsWith("warehouse-") ? "warehouse" : key
    this.panelTargets.forEach(item => { item.hidden = item !== panel })
    this.buttonTargets.forEach(button => {
      button.dataset.active = String(button.dataset.key === key || (button.dataset.key === stage && stage === "warehouse"))
      button.setAttribute("aria-pressed", String(button.dataset.key === this.selected ||
        (button.dataset.key === "warehouse" && this.selected.startsWith("warehouse-"))))
    })
  }

  toggleWarehouses() {
    const wasOpen = !this.popoverTarget.hidden
    this.selected = "warehouse"
    this.show(this.selected)
    if (wasOpen) this.closeWarehouses()
    else this.openWarehouses()
  }

  openWarehouses() {
    if (!this.hasPopoverTarget) return
    this.popoverTarget.hidden = false
    this.warehouseButtonTarget.setAttribute("aria-expanded", "true")
    this.show("warehouse")
  }

  closeWarehouses() {
    if (!this.hasPopoverTarget) return
    this.popoverTarget.hidden = true
    this.warehouseButtonTarget.setAttribute("aria-expanded", "false")
    if (this.selected) this.show(this.selected)
  }

  print() {
    document.body.classList.add("fleet-brief-printing")
    window.addEventListener("afterprint", () => document.body.classList.remove("fleet-brief-printing"), { once: true })
    window.print()
  }
}
