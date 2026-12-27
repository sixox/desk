import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["search", "location", "customer", "packing", "shipment", "summary", "empty", "control"]

  connect() {
    if (this.hasSearchTarget) this.apply()
  }

  selectFilter(event) {
    const { cargoKind: kind, cargoValue: value } = event.currentTarget.dataset
    const select = { location: this.locationTarget, customer: this.customerTarget, packing: this.packingTarget }[kind]
    if (!select) return
    select.value = select.value === value ? "" : value
    this.apply()
    this.summaryTarget.scrollIntoView({ behavior: "smooth", block: "nearest" })
  }

  reset() {
    this.searchTarget.value = ""
    this.locationTarget.value = ""
    this.customerTarget.value = ""
    this.packingTarget.value = ""
    this.apply()
  }

  apply() {
    const search = this.searchTarget.value.trim().toLocaleLowerCase()
    const location = this.locationTarget.value
    const customer = this.customerTarget.value
    const packing = this.packingTarget.value
    let count = 0, weight = 0
    this.shipmentTargets.forEach(row => {
      const matchLocation = !location || row.dataset.location === location ||
        (location === "bnd_all" && ["bnd_port", "bnd_off"].includes(row.dataset.location))
      const show = matchLocation && (!customer || row.dataset.customer === customer) &&
        (!packing || row.dataset.packing === packing) &&
        (!search || row.textContent.toLocaleLowerCase().includes(search))
      row.hidden = !show
      if (show) {
        count += 1
        weight += Number(row.dataset.weight || 0)
      }
    })
    this.emptyTarget.hidden = count > 0
    this.summaryTarget.textContent = `${count} ${count === 1 ? "lot" : "lots"} · ${weight.toLocaleString("en-US", { maximumFractionDigits: 3 })} MT`
    const values = { location, customer, packing }
    this.controlTargets.forEach(control => {
      const active = values[control.dataset.cargoKind] === control.dataset.cargoValue
      control.setAttribute("aria-pressed", String(active))
    })
  }
}
