# Standalone: ruby test/services/car_vin_export_test.rb
require "minitest/autorun"
require_relative "../../app/services/car_vin_export"

class CarVinExportTest < Minitest::Test
  Record = Struct.new(:external_key, :fields)

  def snapshot
    {
      "PIs" => [Record.new("PI-0004", {"Project No." => "05-042"})],
      "Cars" => [
        Record.new("LFMKCFBF0T3088018", {
          "PI No." => "PI-0004", "Brand" => "Toyota",
          "Model" => "RAV4 2.0L Hybrid 2WD Luxury 2026"
        }),
        Record.new("00000000000000001", {
          "Project No." => "00012", "PI No." => "00003",
          "Brand" => "A&B", "Model" => "مدل ۲۰۲۶"
        }),
        Record.new("UNASSIGNED1", {"Brand" => "Other"}),
        Record.new("lfmkcfbf0t3088018", {"Project No." => "05-042"})
      ]
    }
  end

  def test_exact_columns_one_row_per_vin_and_pi_project_fallback
    data = CarVinExport.new(snapshot: snapshot)
    assert_equal 3, data.rows.size
    assert_includes data.rows, ["05-042", "PI-0004", "Toyota RAV4 2.0L Hybrid 2WD Luxury 2026 LFMKCFBF0T3088018"]
    assert_includes data.rows, ["00012", "00003", "A&B مدل ۲۰۲۶ 00000000000000001"]
    assert_includes data.rows, ["", "", "Other UNASSIGNED1"]
    assert data.rows.all? { |row| row.size == 3 }
  end

  def test_project_export_uses_exact_matching_scope
    data = CarVinExport.new(snapshot: snapshot, project: "05-042")
    assert_equal [["05-042", "PI-0004", "Toyota RAV4 2.0L Hybrid 2WD Luxury 2026 LFMKCFBF0T3088018"]], data.rows
    assert_empty CarVinExport.new(snapshot: snapshot, project: "absent").rows
  end

  def test_xlsx_contains_only_three_text_columns_and_no_formulas
    input = snapshot
    input["Cars"] << Record.new("VIN-FORMULA", {"Project No." => "=2+2", "PI No." => "001", "Brand" => "Test"})
    bytes = CarVinExport.new(snapshot: input).xlsx
    files = read_local_entries(bytes)
    sheet = files.fetch("xl/worksheets/sheet1.xml")
    assert_includes sheet, '<dimension ref="A1:C5"/>'
    assert_includes sheet, '<autoFilter ref="A1:C5"/>'
    assert_includes sheet, '<pane ySplit="1"'
    assert_includes sheet, '<t xml:space="preserve">=2+2</t>'
    assert_includes sheet, 'A&amp;B مدل ۲۰۲۶ 00000000000000001'
    assert_includes sheet, '>00003</t>'
    CarVinExport::HEADERS.each { |header| assert_includes sheet, CGI.escapeHTML(header) }
    assert_equal 15, sheet.scan('t="inlineStr"').size
    refute_match(/<f(?:\s|>)/, sheet)
    assert_equal 6, files.size
  end

  def test_empty_snapshot_has_headers_and_no_fake_records
    files = read_local_entries(CarVinExport.new(snapshot: {}).xlsx)
    assert_includes files.fetch("xl/worksheets/sheet1.xml"), '<dimension ref="A1:C1"/>'
    assert_equal 3, files.fetch("xl/worksheets/sheet1.xml").scan('t="inlineStr"').size
  end

  private

  # Test the ZIP local entries and their checksums without an extra gem.
  def read_local_entries(zip)
    offset = 0
    files = {}
    while zip.byteslice(offset, 4).unpack1("V") == 0x04034b50
      signature, _, flags, method, _, _, crc, packed, size, path_length, extra_length =
        zip.byteslice(offset, 30).unpack("VvvvvvVVVvv")
      assert_equal 0, flags
      assert_equal 0, method
      assert_equal size, packed
      name = zip.byteslice(offset + 30, path_length)
      content = zip.byteslice(offset + 30 + path_length + extra_length, size)
      assert_equal crc, Zlib.crc32(content)
      files[name] = content.force_encoding("UTF-8")
      offset += 30 + path_length + extra_length + size
    end
    files
  end
end
