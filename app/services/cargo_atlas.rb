require "bigdecimal"
require "set"

class CargoAtlas
  LOCATIONS = {
    "bnd_off" => { label: "Bandar Abbas · Off Port", short: "Off Port", icon: "ship", detail: "Reported on board near BND", color: "#326a85" },
    "bnd_port" => { label: "Bandar Abbas · Port", short: "Port", icon: "boxes-stacked", detail: "Reported at Bandar Abbas", color: "#278979" },
    "bnd_sailed" => { label: "Bandar Abbas departure", short: "Departure reported", icon: "ship", detail: "Sailed in note · position unconfirmed", color: "#65768c" },
    "jebel_ali" => { label: "Jebel Ali", short: "Jebel Ali", icon: "warehouse", detail: "UAE · onward shipment", color: "#287a80" },
    "mersin_port" => { label: "Mersin · Port / Pending Loading", short: "Mersin Port", icon: "boxes-stacked", detail: "Booking or vessel ETA", color: "#bb873c" },
    "mersin_sailed" => { label: "Mersin Route · Reported Sailed", short: "Mersin Route", icon: "ship", detail: "Departure reported · position unconfirmed", color: "#98668d" },
    "astara" => { label: "Astara · Station", short: "Astara Station", icon: "train", detail: "Rail / Russia route", color: "#4b7f66" },
    "sohar" => { label: "Sohar Connection · Position Unconfirmed", short: "Sohar Connection", icon: "ship", detail: "Connecting vessel ETA · not verified", color: "#528da7" },
    "china_sailed" => { label: "China Route · Position Unconfirmed", short: "China Route", icon: "ship", detail: "Departure reported · position unconfirmed", color: "#88658d" },
    "sailed" => { label: "Reported Sailed · Position Unconfirmed", short: "Reported sailed", icon: "ship", detail: "No confirmed current position", color: "#64748b" },
    "delivered" => { label: "Delivered / Arrived", short: "Arrived", icon: "check-circle", detail: "Payment not marked complete", color: "#338567" },
    "in_transit" => { label: "In transit · Position Unconfirmed", short: "In transit", icon: "truck", detail: "Reported on the way", color: "#5085af" },
    "new_order" => { label: "New orders", short: "New orders", icon: "clipboard-list", detail: "Location not reported", color: "#998039" },
    "unknown" => { label: "Other / Location unconfirmed", short: "Unconfirmed", icon: "location-dot", detail: "Review source status and note", color: "#788696" }
  }.freeze

  MAP_GROUPS = [
    { label: "Mersin", keys: %w[mersin_port], x: 17.95, y: 30.0, tone: "west", icon: "warehouse" },
    { label: "Astara Station", keys: %w[astara], x: 56.4, y: 23.2, tone: "north", icon: "train" },
    { label: "Bandar Abbas", keys: %w[bnd_port bnd_off], x: 76.4, y: 70.1, tone: "bnd", icon: "boxes-stacked" },
    { label: "Jebel Ali", keys: %w[jebel_ali], x: 73.1, y: 79.1, tone: "jebel", icon: "warehouse" },
    { label: "Sohar Connection", keys: %w[sohar], x: 77.6, y: 81.9, tone: "sohar", icon: "ship" }
  ].freeze

  attr_reader :lots, :all_lots, :snapshot, :previous_snapshot, :project, :project_ids

  def initialize(lots:, snapshot: nil, previous_lots: nil, previous_snapshot: nil, project: nil, project_ids: {})
    @snapshot = snapshot
    @previous_snapshot = previous_snapshot
    @project = project
    @project_ids = project_ids
    @all_lots = lots.map { |lot| enrich(lot) }
    @all_lots = @all_lots.select { |lot| lot["project_number"] == project } if project
    @lots = @all_lots.reject { |lot| lot["paid"] }
    @previous_lots = previous_lots&.map { |lot| enrich(lot) }
    @previous_lots = @previous_lots&.select { |lot| lot["project_number"] == project } if project
  end

  def self.location(lot)
    status = CargoCsv.clean(lot["situation"]).upcase
    section = CargoCsv.clean(lot["section"]).upcase
    note = CargoCsv.clean(lot["note"]).upcase
    shipping = CargoCsv.clean(lot["shipping"]).upcase
    destination = CargoCsv.clean(lot["destination"]).upcase
    # Prefer an explicit, completed departure in the notes to the older AT BND
    # cell; do not infer a ship's actual position from a planned departure.
    sailed_note = note.match?(/\bSAILED\s+OUT\b/) && !note.match?(/\b(?:WILL|TO BE|AWAIT|EXPECT|SCHEDULE|NOT|YET)\b/)
    return "bnd_sailed" if status.match?(/\A(?:AT BND|AT BANDAR ABBAS)\z/) && sailed_note
    return "bnd_off" if status.match?(/ON\s*BOARD.*(?:BND|BANDAR ABBAS)/)
    return "jebel_ali" if status.match?(/\A(?:AT\s+)?JEBEL ALI\z/) || (section.include?("CARGO AT JEBEL ALI") && status.empty?)
    return "astara" if status.include?("ASTARA") || (section.include?("RUSSIA PRIORITY") && note.include?("ASTARA"))
    return "mersin_port" if status.match?(/\A(?:AT\s+)?MERSIN(?: PORT)?\z/)
    return "bnd_port" if status.match?(/\A(?:AT BND|AT BANDAR ABBAS)\z/)
    return "delivered" if status.match?(/ARRIVED AT DESTINATION|\ADELIVERED\z/)
    return "sohar" if note.include?("SOHAR") && (section.include?("VESSEL SAILED") || status.match?(/SAIL/))
    if status.match?(/SAIL(?:ED)?\s+OUT|\bSAILED\b/) || section.include?("VESSEL SAILED")
      return "mersin_sailed" if shipping.include?("MERSIN")
      return "china_sailed" if destination == "CHINA"
      return "sailed"
    end
    return "in_transit" if status.match?(/ON THE WAY|IN TRANSIT/)
    return "bnd_port" if section.include?("CARGO AT BND") && status.empty?
    return "mersin_port" if section.include?("MERSIN PRIORITY") && status.empty?
    return "new_order" if section.include?("NEW ORDERS")
    "unknown"
  end

  # Only display operational notes, not payment amounts embedded in free text.
  def self.display_note(note, section)
    text = CargoCsv.clean(note)
    return "Partial payment received · Balance pending" if text.match?(/\b(?:USD|AED|EUR|RIAL|IRR|DOLLARS?)\b/i) && text.match?(/payment|received|balance/i)
    return "Payment details recorded" if text.match?(/\b(?:USD|AED|EUR|RIAL|IRR|DOLLARS?)\b/i) || text.match?(/[$€£]\s*\d/)
    return "Awaiting customer payment" if text.empty? && section.to_s.upcase.include?("WAITING FOR PAYMENT")
    text
  end

  def enrich(lot)
    pack = CargoCsv.clean(lot["packing"]).upcase
    pack = "Drums" if %w[DRUM DRUMS].include?(pack)
    pack = "Not recorded" if pack.empty?
    customer = CargoCsv.clean(lot["customer"]).upcase
    customer = "Not recorded" if customer.empty?
    lot.merge("location" => self.class.location(lot), "pack_group" => pack,
              "customer_group" => customer, "display_note" => self.class.display_note(lot["note"], lot["section"]))
  end

  def weight(rows = lots)
    rows.sum(BigDecimal("0")) { |lot| lot["weight"].to_s.empty? ? BigDecimal("0") : BigDecimal(lot["weight"]) }
  end

  def groups(key, rows = lots)
    rows.group_by { |lot| lot[key] }.map { |value, items| { key: value, count: items.size, weight: weight(items) } }
        .sort_by { |g| [-g[:weight], g[:key].to_s] }
  end

  def customers = groups("customer_group")
  def packaging = groups("pack_group")
  def locations = LOCATIONS.keys.filter_map { |key| stats_for([key]).merge(key: key) if lots.any? { |lot| lot["location"] == key } }
  def paid_count = all_lots.count { |lot| lot["paid"] }
  def missing_weights = lots.count { |lot| lot["weight"].to_s.empty? }
  def linked_count = lots.count { |lot| project_ids.key?(lot["project_number"]) }

  def stats_for(keys)
    rows = lots.select { |lot| keys.include?(lot["location"]) }
    { count: rows.size, weight: weight(rows) }
  end

  def project_stats
    lots.group_by { |lot| lot["project_number"] }.reject { |key, _| key.nil? }
        .transform_values { |items| { count: items.size, weight: weight(items) } }
  end

  # Match unique lot labels only; ambiguous duplicates are compared as a group
  # rather than inventing individual identities. Payments and location changes
  # remain visible when a lot moves out of the open register.
  def changes
    return [] unless @previous_lots
    before = @previous_lots.group_by { |lot| lot["lot_key"] }
    after = all_lots.group_by { |lot| lot["lot_key"] }
    (before.keys | after.keys).filter_map do |key|
      old_rows = before.fetch(key, [])
      new_rows = after.fetch(key, [])
      old_open = old_rows.reject { |lot| lot["paid"] }
      new_open = new_rows.reject { |lot| lot["paid"] }
      next if old_open.empty? && new_open.empty?
      if old_rows.empty?
        { project: new_rows.first["project"], detail: "Added to snapshot" }
      elsif new_rows.empty?
        { project: old_rows.first["project"], detail: "No longer in snapshot" }
      elsif old_rows.size != 1 || new_rows.size != 1
        next if old_rows.map { |row| comparable(row) }.sort_by(&:to_s) == new_rows.map { |row| comparable(row) }.sort_by(&:to_s)
        { project: new_rows.first["project"], detail: "Multiple lots changed (#{old_rows.size} → #{new_rows.size})" }
      else
        old, new_lot = old_rows.first, new_rows.first
        next if comparable(old) == comparable(new_lot)
        fields = []
        fields << (new_lot["paid"] ? "Payment received" : "Reopened") if old["paid"] != new_lot["paid"]
        fields << "#{LOCATIONS.fetch(old['location'])[:short]} → #{LOCATIONS.fetch(new_lot['location'])[:short]}" if old["location"] != new_lot["location"]
        fields << "MT: #{old['weight']} → #{new_lot['weight']}" if old["weight"] != new_lot["weight"]
        fields << "Status / note updated" if old["situation"] != new_lot["situation"] || old["display_note"] != new_lot["display_note"]
        fields << "Shipment details updated" if fields.empty?
        { project: new_lot["project"], detail: fields.join(" · ") }
      end
    end
  end

  private

  def comparable(row)
    row.values_at("paid", "location", "weight", "customer_group", "pi", "product", "pack_group",
                  "destination", "shipping", "situation", "display_note", "section")
  end
end
