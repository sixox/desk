import { Controller } from "@hotwired/stimulus"

// The templates contain existing Rails route links with the selected date.
// No attendance data is submitted or modified by selecting a calendar cell.
export default class extends Controller {
  static targets = ["day", "template", "detail"]

  connect() {
    const current = this.dayTargets.find((day) => day.classList.contains("mp-day-today"))
    if (current) this.show(current)
  }

  select(event) {
    this.show(event.currentTarget)
    // Keep the selected cell visible on desktop; on small screens reveal the
    // detail panel, which contains the existing request links.
    if (window.matchMedia("(max-width: 720px)").matches) {
      this.detailTarget.scrollIntoView({ block: "nearest", behavior: "smooth" })
    }
  }

  show(button) {
    const date = button.dataset.date
    const template = this.templateTargets.find((item) => item.dataset.date === date)
    if (!template) return
    this.dayTargets.forEach((day) => {
      const active = day === button
      day.classList.toggle("mp-day-selected", active)
      day.setAttribute("aria-pressed", active ? "true" : "false")
    })
    this.detailTarget.replaceChildren(template.content.cloneNode(true))
  }
}
