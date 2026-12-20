require "cgi"
require "zlib"

# Three-column Excel file for Finance, generated from the current imported
# snapshot. No gem, database write, temporary server file or formula is needed.
class CarVinExport
  CONTENT_TYPE = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet".freeze
  HEADERS = ["Project No.", "Purchase PI No.", "Brand + Model + VIN"].freeze

  attr_reader :rows

  def initialize(snapshot:, project: nil)
    pis = snapshot.fetch("PIs", []).to_h { |record| [identity(record.external_key), record.fields] }
    entries = snapshot.fetch("Cars", []).filter_map do |record|
      fields = record.fields
      vin = text(record.external_key)
      next unless vin

      pi_number = text(fields["PI No."])
      project_number = text(fields["Project No."]) || text(pis.dig(identity(pi_number), "Project No."))
      next if project && identity(project_number) != identity(project)

      description = [text(fields["Brand"]), text(fields["Model"]), vin].compact.join(" ")
      [identity(vin), project_number.to_s, pi_number.to_s, description]
    end
    # A VIN identifies a car, not a PI quantity. Missing project/PI is left
    # blank rather than silently dropping a vehicle from the accounting list.
    @rows = entries.uniq(&:first)
                   .sort_by { |vin, number, pi, _| [identity(number), identity(pi), vin] }
                   .map { |_, number, pi, description| [number, pi, description] }
  end

  def xlsx
    parts = {
      "[Content_Types].xml" => content_types,
      "_rels/.rels" => package_relationships,
      "xl/workbook.xml" => workbook,
      "xl/_rels/workbook.xml.rels" => workbook_relationships,
      "xl/styles.xml" => styles,
      "xl/worksheets/sheet1.xml" => worksheet
    }
    zip_store(parts)
  end

  private

  def text(value)
    value = value.to_s.strip
    value.empty? ? nil : value
  end

  def identity(value)
    value.to_s.strip.downcase
  end

  # OOXML inline strings, not auto-typed numbers or formulas. This preserves
  # leading zeroes, hyphenated project IDs, long VINs and formula-like text.
  def xml_text(value)
    value = value.to_s.encode("UTF-8", invalid: :replace, undef: :replace)
    value = value.gsub(/_x[0-9a-fA-F]{4}_/) { |sequence| "_x005F_#{sequence[1..-1]}" }
    value = value.gsub(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\ufffe\uffff]/) { |character| format("_x%04X_", character.ord) }
    CGI.escapeHTML(value.gsub("\r", "_x000D_"))
  end

  def worksheet
    records = [HEADERS] + rows
    last_row = records.length
    body = records.map.with_index(1) do |record, index|
      style = index == 1 ? 1 : 0
      cells = record.map.with_index do |value, column|
        ref = "#{('A'.ord + column).chr}#{index}"
        %(<c r="#{ref}" s="#{style}" t="inlineStr"><is><t xml:space="preserve">#{xml_text(value)}</t></is></c>)
      end.join
      height = index == 1 ? ' ht="24" customHeight="1"' : ""
      %(<row r="#{index}"#{height}>#{cells}</row>)
    end.join

    <<~XML
      <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
      <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
        <dimension ref="A1:C#{last_row}"/>
        <sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/><selection pane="bottomLeft" activeCell="A2" sqref="A2"/></sheetView></sheetViews>
        <sheetFormatPr defaultRowHeight="16"/>
        <cols><col min="1" max="1" width="22" customWidth="1"/><col min="2" max="2" width="32" customWidth="1"/><col min="3" max="3" width="100" customWidth="1"/></cols>
        <sheetData>#{body}</sheetData>
        <autoFilter ref="A1:C#{last_row}"/>
      </worksheet>
    XML
  end

  def content_types
    <<~XML
      <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
      <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
        <Default Extension="xml" ContentType="application/xml"/>
        <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
        <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
        <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
      </Types>
    XML
  end

  def package_relationships
    <<~XML
      <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
      <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
      </Relationships>
    XML
  end

  def workbook
    <<~XML
      <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
      <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
        <bookViews><workbookView/></bookViews>
        <sheets><sheet name="VINs" sheetId="1" r:id="rId1"/></sheets>
      </workbook>
    XML
  end

  def workbook_relationships
    <<~XML
      <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
      <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
        <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
      </Relationships>
    XML
  end

  def styles
    <<~XML
      <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
      <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
        <fonts count="2"><font><sz val="10"/><name val="Calibri"/></font><font><b/><sz val="10"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font></fonts>
        <fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF293D59"/><bgColor indexed="64"/></patternFill></fill></fills>
        <borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>
        <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
        <cellXfs count="2">
          <xf numFmtId="49" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyAlignment="1"><alignment vertical="center"/></xf>
          <xf numFmtId="49" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1" applyNumberFormat="1" applyAlignment="1"><alignment vertical="center"/></xf>
        </cellXfs>
        <cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
      </styleSheet>
    XML
  end

  # A small standard ZIP container (stored entries, no binary dependency).
  # Workbook parts are fixed trusted paths; imported values only enter XML.
  def zip_store(parts)
    output = +"".b
    directory = +"".b
    parts.each do |name, content|
      path = name.b
      bytes = content.b
      crc = Zlib.crc32(bytes)
      size = bytes.bytesize
      offset = output.bytesize
      # DOS date 1980-01-01. No compression, data descriptor or extra fields.
      output << [0x04034b50, 20, 0, 0, 0, 33, crc, size, size, path.bytesize, 0].pack("VvvvvvVVVvv")
      output << path << bytes
      directory << [0x02014b50, 20, 20, 0, 0, 0, 33, crc, size, size, path.bytesize, 0, 0, 0, 0, 0, offset].pack("VvvvvvvVVVvvvvvVV")
      directory << path
    end
    directory_offset = output.bytesize
    output << directory
    output << [0x06054b50, 0, 0, parts.size, parts.size, directory.bytesize, directory_offset, 0].pack("VvvvvVVv")
    output
  end
end
