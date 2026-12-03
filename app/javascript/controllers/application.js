import { Application, Controller } from "@hotwired/stimulus"

const application = Application.start()
application.debug = false
window.Stimulus = application

class MessageObserversController extends Controller {
  static targets = ["search", "option", "checkbox", "selectedCount", "selected", "empty", "receiver", "selectedOnly", "list", "department"]

  connect() {
    this.onlySelected = false
    this.receiverChanged()
  }

  filter() {
    const query = this.hasSearchTarget ? this.searchTarget.value.trim().toLocaleLowerCase() : ""
    const department = this.hasDepartmentTarget ? this.departmentTarget.value : ""
    let visible = 0
    const active = document.activeElement

    this.optionTargets.forEach(option => {
      const checkbox = option.querySelector('input[type="checkbox"]')
      const matches = (option.dataset.searchText || "").toLocaleLowerCase().includes(query)
      const matchesDepartment = !department || option.dataset.department === department
      const hide = !checkbox || checkbox.disabled || !matches || !matchesDepartment || (this.onlySelected && !checkbox.checked)
      // Keep keyboard focus on a visible control when a selected-only row is removed.
      if (hide && option.contains(active) && this.hasSelectedOnlyTarget) {
        this.selectedOnlyTarget.focus({ preventScroll: true })
      }
      option.hidden = hide
      if (!hide) visible += 1
    })

    if (this.hasEmptyTarget) this.emptyTarget.hidden = visible !== 0
  }

  receiverChanged() {
    if (this.hasReceiverTarget) {
      this.checkboxTargets.forEach(checkbox => {
        const excluded = checkbox.value === this.receiverTarget.value
        if (excluded) checkbox.checked = false
        checkbox.disabled = excluded
      })
    }
    this.filter()
    this.refreshSummary()
  }

  toggleSelected() {
    this.onlySelected = !this.onlySelected
    if (this.hasSelectedOnlyTarget) {
      this.selectedOnlyTarget.setAttribute("aria-pressed", String(this.onlySelected))
    }
    this.filter()
  }

  update() {
    // Do not rebuild or move any checkbox/label nodes on selection.
    // The summary has a fixed one-line height, so the modal cannot jump as it grows.
    this.refreshSummary()
    if (this.onlySelected) this.filter()
  }

  refreshSummary() {
    const chosen = this.checkboxTargets.filter(checkbox => checkbox.checked && !checkbox.disabled)
    if (this.hasSelectedCountTarget) this.selectedCountTarget.textContent = `${chosen.length} selected`
    if (this.hasSelectedTarget) {
      const names = chosen.map(checkbox => checkbox.dataset.userName || "Selected user").join(", ")
      this.selectedTarget.textContent = names || "No observers selected"
      this.selectedTarget.title = names
    }
  }
}

application.register("message-observers", MessageObserversController)
export { application }
