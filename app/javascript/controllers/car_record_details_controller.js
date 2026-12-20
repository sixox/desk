import { Controller } from "@hotwired/stimulus"

// The details window is in the browser's top layer, not a narrow table cell.
export default class extends Controller {
  static targets = ["dialog", "trigger"]

  open() {
    if (!this.dialogTarget.open) this.dialogTarget.showModal()
  }

  close() {
    if (this.hasDialogTarget && this.dialogTarget.open) this.dialogTarget.close()
  }

  dismissBackdrop(event) {
    if (event.target !== this.dialogTarget) return
    const box = this.dialogTarget.getBoundingClientRect()
    if (event.clientX < box.left || event.clientX > box.right ||
        event.clientY < box.top || event.clientY > box.bottom) this.close()
  }

  restoreFocus() {
    if (this.hasTriggerTarget && this.triggerTarget.isConnected) {
      this.triggerTarget.focus({ preventScroll: true })
    }
  }

  disconnect() {
    this.close()
  }
}
