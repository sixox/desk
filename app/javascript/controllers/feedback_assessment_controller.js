import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["question", "progress", "count", "section", "navCount", "jump"]

  connect() {
    this.updateProgress()
  }

  updateProgress() {
    const total = this.questionTargets.length
    let completed = 0
    this.questionTargets.forEach(question => {
      const answered = Boolean(question.querySelector("input[type=radio]:checked"))
      question.classList.toggle("is-answered", answered)
      if (answered) completed += 1
    })
    const percent = total ? Math.round(completed / total * 100) : 0
    if (this.hasCountTarget) this.countTarget.textContent = completed
    if (this.hasProgressTarget) {
      this.progressTarget.style.width = percent + "%"
      this.progressTarget.parentElement.setAttribute("aria-valuenow", percent)
    }
    if (this.hasJumpTarget) this.jumpTarget.hidden = total === completed
    this.sectionTargets.forEach(section => {
      const questions = Array.from(section.querySelectorAll(".fb-question"))
      const answered = questions.filter(question => question.querySelector("input[type=radio]:checked")).length
      const counter = section.querySelector("[data-section-progress]")
      if (counter) counter.textContent = answered + " از " + questions.length
      const nav = this.navCountTargets.find(item => item.dataset.section === section.dataset.section)
      if (nav) {
        nav.textContent = answered + "/" + questions.length
        nav.classList.toggle("is-complete", answered === questions.length)
      }
    })
  }

  jumpToUnanswered() {
    const first = this.questionTargets.find(question => !question.querySelector("input[type=radio]:checked"))
    if (!first) return
    first.scrollIntoView({ behavior: "smooth", block: "center" })
    const control = first.querySelector("input[type=radio]")
    if (control) control.focus({ preventScroll: true })
  }

  confirmSubmission(event) {
    if (event.submitter?.value !== "submit") return
    if (!window.confirm("پس از ثبت نهایی، امکان ویرایش پاسخ‌ها وجود ندارد. فرم ثبت شود؟")) event.preventDefault()
  }
}
