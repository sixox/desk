require "csv"
require "bigdecimal"

# The workbook export has section headings, repeated/merged cells and an
# unnamed notes column. Parsing it as a single header-based table loses lots.
class CargoCsv
  class ImportError < StandardError; end
  MAX_BYTES = 2 * 1024 * 1024
  MAX_LOTS = 5_000
  COLUMNS = {
    project: /\APROJECT\s*(?:NO\.?|NUMBER)\z/,
    pi: /\API\s*(?:NO\.?|NUMBER)\z/,
    customer: /\ACUSTOMER\z/, product: /\APRODUCT\z/, packing: /\APACK(?:ING|AGING)\z/,
    weight: /\ANET\s*WEIGHT\s*(?:\(MT\)|MT)?\z/,
    destination: /\A(?:PORT|DESTINATION)\z/,
    shipping: /\A(?:SIPPING|SHIPPING|SHIPMENT)\s*METHOD\z/,
    situation: /\A(?:SITUATION|STATUS)\z/
  }.freeze
  INHERITED = %w[pi customer product packing destination shipping].freeze

  def self.clean(value)
    value.to_s.strip.gsub(/[[:space:]]+/, " ")
  end

  # Only match a real Desk project number, optionally followed by known lot
  # suffixes. Preserve raw lot labels in the register; do not infer by PI/customer.
  def self.project_number(value)
    match = clean(value).upcase.match(/\A(14\d{2}-\d{4}|\d{2}-\d{1,3})(?:\s*[- ]?\s*PART\s*\d+|\s*\([^()]+\)|\s*\/\s*\d+)*\z/)
    return nil unless match
    prefix, serial = match[1].split("-", 2)
    "#{prefix}-#{serial.rjust(prefix.length == 2 ? 3 : 4, '0')}"
  end

  def self.lot_key(value)
    text = clean(value).upcase
    base = project_number(text)
    return text unless base
    suffix = text.sub(/\A(?:14\d{2}-\d{4}|\d{2}-\d{1,3})/, "")
    suffix = suffix.gsub(/\s*[- ]?\s*PART\s*(\d+)/, '-PART\1').gsub(/\s+/, "")
    "#{base}#{suffix}"
  end

  def self.paid_section?(section)
    clean(section).upcase.match?(/\A(?:PAYMENT HAS BEEN RECEIVED|PAYMENT RECEIVED|FULLY PAID|PAID IN FULL)\b/)
  end

  def self.parse(raw)
    raise ImportError, "CSV file is empty." if raw.nil? || raw.empty?
    raise ImportError, "CSV exceeds the 2 MB limit." if raw.bytesize > MAX_BYTES
    source = raw.dup.force_encoding("UTF-8").delete_prefix("\uFEFF")
    raise ImportError, "Save the Excel file as CSV UTF-8 before uploading." unless source.valid_encoding?
    rows = CSV.parse(source, row_sep: :auto)
    header = nil
    section = nil
    previous = nil
    lots = []
    rows.each_with_index do |row, idx|
      cells = row.map { |value| clean(value) }
      nonempty = cells.reject(&:empty?)
      next if nonempty.empty?
      uppercase = cells.map(&:upcase)
      possible = COLUMNS.transform_values { |pattern| uppercase.index { |value| pattern.match?(value) } }
      if possible.values.all?
        header = possible
        header[:row] = uppercase.index("ROW") || 0
        # The source has a deliberately blank heading for the notes column.
        header[:note] = uppercase.index { |value| %w[NOTE NOTES REMARKS].include?(value) } || (header.values.max + 1)
        previous = nil
        next
      end
      if nonempty.size == 1 && cells[0] == nonempty.first && cells[0].match?(/[[:alpha:]]/)
        section = nonempty.first
        previous = nil
        next
      end
      raise ImportError, "Row #{idx + 1}: expected the shipment header before data." unless header
      raise ImportError, "Row #{idx + 1}: section heading is missing." unless section
      values = header.reject { |key, _| key == :row }.to_h { |key, index| [key.to_s, cells[index].to_s] }
      if values["project"].empty?
        # Ignore an entirely blank register line, never discard data silently.
        next if values.values.all?(&:empty?)
        raise ImportError, "Row #{idx + 1}: project number is missing."
      end
      values["project_number"] = project_number(values["project"])
      values["lot_key"] = lot_key(values["project"])
      # Only fill merged columns on a continuation of the SAME project.
      if cells[header[:row]].to_s.empty? && previous && values["project_number"] &&
         values["project_number"] == previous["project_number"]
        INHERITED.each { |key| values[key] = previous[key] if values[key].empty? }
      end
      weight = values["weight"]
      unless weight.empty?
        unless weight.match?(/\A(?:\d+|\d{1,3}(?:,\d{3})+)(?:\.\d+)?\z/)
          raise ImportError, "Row #{idx + 1}: invalid net weight (MT)."
        end
        amount = BigDecimal(weight.delete(","))
        raise ImportError, "Row #{idx + 1}: net weight is out of range." if amount > 1_000_000_000
        values["weight"] = amount.to_s("F")
      end
      values["section"] = section
      values["source_row"] = idx + 1
      values["paid"] = paid_section?(section) || values["note"].match?(/\A(?:PAYMENT DONE|FULL PAYMENT RECEIVED|PAYMENT HAS BEEN RECEIVED)\z/i)
      lots << values
      raise ImportError, "CSV exceeds #{MAX_LOTS} lots." if lots.size > MAX_LOTS
      previous = values
    end
    raise ImportError, "No shipment rows found. Check the original workbook structure." unless header && lots.any?
    lots
  rescue CSV::MalformedCSVError => e
    raise ImportError, "Invalid CSV format: #{e.message}"
  end
end
