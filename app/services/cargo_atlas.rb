require "bigdecimal"
require "date"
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

  # Compare saved snapshots, not the current time or live vessel positions.
  # Each entry represents one confidently matched lot, or an explicitly
  # ambiguous group when duplicate workbook labels prevent reliable matching.
  CHANGE_FIELDS = [
    ["paid", "Open register"],
    ["location", "Location group"],
    ["situation", "Reported status"],
    ["note", "Operational note"],
    ["weight", "Net weight (MT)"],
    ["customer_group", "Customer"],
    ["pi", "PI number"],
    ["product", "Product"],
    ["pack_group", "Packaging"],
    ["destination", "Destination"],
    ["shipping", "Shipping method"],
    ["section", "Workbook section"]
  ].freeze

  def changes
    return [] unless @previous_lots

    @changes ||= begin
      before = @previous_lots.group_by { |lot| lot["lot_key"] }
      after = all_lots.group_by { |lot| lot["lot_key"] }
      (after.keys | before.keys).flat_map do |key|
        compare_lot_group(before.fetch(key, []), after.fetch(key, []))
      end
    end
  end

  def change_summary
    return nil unless @previous_lots

    previous_open = @previous_lots.reject { |lot| lot["paid"] }
    entries = changes
    {
      previous_count: previous_open.size,
      current_count: lots.size,
      previous_weight: weight(previous_open),
      current_weight: weight,
      previous_missing_weights: previous_open.count { |lot| lot["weight"].to_s.empty? },
      current_missing_weights: missing_weights,
      added: entries.count { |entry| entry[:kind] == :added },
      reopened: entries.count { |entry| entry[:kind] == :reopened },
      marked_paid: entries.count { |entry| entry[:kind] == :paid },
      removed: entries.count { |entry| entry[:kind] == :removed },
      updated: entries.count { |entry| entry[:kind] == :updated },
      ambiguous: entries.count { |entry| entry[:kind] == :ambiguous }
    }
  end

  private

  def normalized(value)
    CargoCsv.clean(value).downcase
  end

  def comparison_value(row, key)
    return row["paid"] if key == "paid"
    return row["weight"].to_s.empty? ? nil : BigDecimal(row["weight"]) if key == "weight"
    # Compare source notes as well as their safe display values. This detects a
    # changed note even when both snapshots redact the same sensitive amounts.
    return [normalized(row["note"]), normalized(change_note(row))] if key == "note"

    normalized(row[key])
  end

  def signature(row)
    CHANGE_FIELDS.map { |key, _| comparison_value(row, key) }
  end

  def compare_lot_group(before, after)
    return [] if (before + after).none? { |row| !row["paid"] }

    # Unique full lot labels (including part suffixes) are the primary key.
    return [compare_pair(before.first, after.first)].compact if before.size <= 1 && after.size <= 1

    # Cancel exact matching rows as a multiset; row order is not identity.
    by_signature = after.group_by { |row| signature(row) }
    old_remaining = before.reject { |row| !by_signature.fetch(signature(row), []).pop.nil? }
    new_remaining = by_signature.values.flatten(1)
    entries = []

    # For duplicates, require a unique corroborating PI/customer/product (and
    # weight when needed). Never match different lots by their CSV row number.
    [true, false].each do |include_weight|
      old_groups = old_remaining.group_by { |row| duplicate_identity(row, include_weight) }
      new_groups = new_remaining.group_by { |row| duplicate_identity(row, include_weight) }
      old_groups.each do |identity, old_rows|
        new_rows = new_groups[identity]
        next unless identity && old_rows.size == 1 && new_rows&.size == 1

        old_row, new_row = old_rows.first, new_rows.first
        entry = compare_pair(old_row, new_row)
        entries << entry if entry
        old_remaining = old_remaining.reject { |row| row.equal?(old_row) }
        new_remaining = new_remaining.reject { |row| row.equal?(new_row) }
      end
    end

    if old_remaining.empty? || new_remaining.empty?
      entries.concat(old_remaining.filter_map { |row| compare_pair(row, nil) })
      entries.concat(new_remaining.filter_map { |row| compare_pair(nil, row) })
    elsif (old_remaining + new_remaining).any? { |row| !row["paid"] }
      # Keep the unmatched rows visible instead of falsely asserting that a
      # specific vessel, lot or customer changed into a different one.
      representative = new_remaining.find { |row| !row["paid"] } || old_remaining.find { |row| !row["paid"] }
      entries << {
        project: representative["project"], project_number: representative["project_number"],
        customer: nil, weight: nil, pi: nil, kind: :ambiguous,
        fields: [{
          key: "ambiguous", label: "Unmatched rows (duplicate lot label)",
          before: old_remaining.map { |row| describe_unmatched(row) },
          after: new_remaining.map { |row| describe_unmatched(row) },
          hint: "These rows cannot be paired reliably. Check their PI numbers or lot labels in the workbook."
        }]
      }
    end
    entries
  end

  def duplicate_identity(row, include_weight)
    values = %w[pi customer product].map { |key| normalized(row[key]) }
    return nil if values.any?(&:empty?)

    if include_weight
      value = comparison_value(row, "weight")
      return nil unless value
      values << value
    end
    values
  end

  def compare_pair(old_row, new_row)
    old_open = old_row && !old_row["paid"]
    new_open = new_row && !new_row["paid"]
    return nil unless old_open || new_open

    kind = if old_row.nil?
             :added
           elsif new_row.nil?
             :removed
           elsif old_open && !new_open
             :paid
           elsif !old_open && new_open
             :reopened
           else
             :updated
           end

    fields = CHANGE_FIELDS.filter_map do |key, label|
      if old_row && new_row
        next if comparison_value(old_row, key) == comparison_value(new_row, key)
      elsif key != "paid"
        # Added/removed rows still retain useful register context; skip empty
        # fields rather than displaying a long list of missing-value changes.
        existing = new_row || old_row
        next if change_value(existing, key).nil?
      end

      previous = change_value(old_row, key)
      current = change_value(new_row, key)
      hint = if key == "note" && old_row && new_row
               if normalized(previous) == normalized(current) && normalized(old_row["note"]) != normalized(new_row["note"])
                 "Source note changed; financial details omitted."
               else
                 eta_change_hint(previous, current)
               end
             end
      { key: key, label: label, before: previous, after: current, hint: hint }
    end

    return nil if fields.empty?
    representative = new_open ? new_row : old_row
    {
      project: representative["project"],
      project_number: representative["project_number"],
      customer: representative["customer_group"],
      weight: representative["weight"].to_s.empty? ? nil : BigDecimal(representative["weight"]),
      pi: representative["pi"],
      kind: kind,
      fields: fields
    }
  end

  def change_value(row, key)
    return "Not listed in snapshot" if key == "paid" && row.nil?
    return nil unless row
    case key
    when "paid"
      row["paid"] ? "Not open · marked paid in CSV" : "Open"
    when "location"
      LOCATIONS.fetch(row["location"])[:label]
    when "note"
      change_note(row)
    when "weight"
      row["weight"].to_s.empty? ? nil : BigDecimal(row["weight"])
    else
      value = CargoCsv.clean(row[key])
      value.empty? ? nil : value
    end
  end

  # Follow the same financial-note privacy boundary as the existing dashboard.
  # The source is compared internally, but never passed verbatim to the view
  # when it contains commercial amounts or margins.
  def change_note(row)
    raw = CargoCsv.clean(row["note"])
    shown = row["display_note"].to_s
    if raw.match?(/\b(?:MARGIN|PROFIT|UNIT PRICE|PRICE PER MT)\b/i) && raw.match?(/\d/)
      return "Commercial figures omitted"
    end
    if raw.match?(/\b(?:USD|AED|EUR|RIAL|IRR|DOLLARS?|TOMANS?|USDT|GBP|CNY|RMB)\b|[$€£]/i)
      return shown == raw ? "Financial details omitted" : shown
    end
    # Also suppress unlabelled commercial amounts while retaining payment notes
    # with no numbers and plain operational dates.
    if raw.match?(/\b(?:payment|paid|received|balance|amount)\b/i) &&
       raw.gsub(/\b\d{1,2}[-\/.]\d{1,2}[-\/.]\d{2,4}\b/, "").match?(/\d{4,}|\d+[,.]\d{3}\b/)
      return "Payment details recorded · financial amounts omitted"
    end
    shown.empty? ? nil : shown
  end

  def describe_unmatched(row)
    values = CHANGE_FIELDS.filter_map do |key, label|
      value = change_value(row, key)
      next if value.nil?
      value = value.to_s("F") if value.is_a?(BigDecimal)
      "#{label}: #{value}"
    end
    "#{row['project']} · #{values.join(' · ')}"
  end

  # Report a change in an explicitly written ETA only when both notes contain
  # one unambiguous D-M-Y ETA and refer to the same named milestone. No guesses
  # based on today's date, arrival, departure, or undated promises.
  def explicit_eta(value)
    text = CargoCsv.clean(value)
    return nil unless text.scan(/\bETA\b/i).size == 1
    dates = text.scan(/\b\d{1,2}[-\/.]\d{1,2}[-\/.](?:\d{4}|\d{2})\b/)
    return nil unless dates.size == 1

    match = text.match(/\bETA\b([^;.!?\d]*?)\b(\d{1,2})[-\/.](\d{1,2})[-\/.](\d{4}|\d{2})\b/i)
    return nil unless match

    year = match[4].to_i
    year += 2000 if match[4].length == 2
    [normalized(match[1]).gsub(/[^a-z0-9 ]/, "").strip, Date.new(year, match[3].to_i, match[2].to_i)]
  rescue ArgumentError
    nil
  end

  def eta_change_hint(previous, current)
    old_eta = explicit_eta(previous)
    new_eta = explicit_eta(current)
    return nil unless old_eta && new_eta && old_eta.first == new_eta.first

    days = (new_eta.last - old_eta.last).to_i
    return nil if days.zero?

    "Reported ETA moved #{days.abs} #{days.abs == 1 ? 'day' : 'days'} #{days.positive? ? 'later' : 'earlier'}"
  end
end
