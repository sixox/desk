import { Application, Controller } from "@hotwired/stimulus"

const application = Application.start()

application.debug = false
window.Stimulus = application

class MessageObserversController extends Controller {
  static targets = ["search", "option", "checkbox", "selectedCount", "selected", "empty", "receiver"]

  connect() {
    this.receiverChanged()
    this.filter()
    this.update()
  }

  filter() {
    const query = this.hasSearchTarget ? this.searchTarget.value.trim().toLowerCase() : ""
    let visibleCount = 0

    this.optionTargets.forEach((option) => {
      const checkbox = this.checkboxTargets.find((item) => option.contains(item))
      const isReceiver = checkbox && this.hasReceiverTarget && checkbox.value === this.receiverTarget.value
      const searchable = (option.dataset.searchText || option.textContent || "").toLowerCase()
      option.hidden = isReceiver || (query.length > 0 && !searchable.includes(query))
      if (!option.hidden) visibleCount += 1
    })

    if (this.hasEmptyTarget) this.emptyTarget.hidden = visibleCount > 0
  }

  receiverChanged() {
    if (this.hasReceiverTarget) {
      this.checkboxTargets.forEach((checkbox) => {
        const excluded = checkbox.value === this.receiverTarget.value
        if (excluded && checkbox.checked) checkbox.checked = false
        checkbox.disabled = excluded

        const option = this.optionTargets.find((item) => item.contains(checkbox))
        if (option) option.classList.toggle("is-excluded", excluded)
      })
    }
    this.filter()
    this.update()
  }

  update() {
    const selected = this.checkboxTargets.filter((checkbox) => checkbox.checked && !checkbox.disabled)

    if (this.hasSelectedCountTarget) {
      this.selectedCountTarget.textContent = `${selected.length} selected`
    }

    if (!this.hasSelectedTarget) return
    this.selectedTarget.replaceChildren()

    selected.slice(0, 8).forEach((checkbox) => {
      const chip = document.createElement("span")
      chip.className = "message-observer-chip"
      chip.textContent = checkbox.dataset.userName || "Selected user"
      this.selectedTarget.appendChild(chip)
    })

    if (selected.length > 8) {
      const more = document.createElement("span")
      more.className = "message-observer-chip message-observer-chip--more"
      more.textContent = `+${selected.length - 8} more`
      this.selectedTarget.appendChild(more)
    }
  }
}

application.register("message-observers", MessageObserversController)

export { application }
