require "minitest/autorun"
require_relative "../../app/services/cargo_csv"
require_relative "../../app/services/cargo_atlas"

class CargoAtlasTest < Minitest::Test
  HEADER = "ROW,PROJECT NO,PI NO.,CUSTOMER,PRODUCT,PACKING,NET WEIGHT (MT),PORT,SIPPING METHOD,SITUATION,"
  def csv(*rows)
    ([ "PAYMENT HAS BEEN RECEIVED", HEADER,
       "1,05-001,A-1,PAID CUSTOMER,60/70,DRUM,10,INDIA,SHIP,AT BND,",
       "WAITING FOR PAYMENT FROM CUSTOMER" ] + rows).join("\n")
  end

  def atlas(*rows, **options)
    CargoAtlas.new(lots: CargoCsv.parse(csv(*rows)), **options)
  end

  def test_open_lots_payments_parts_project_matching_and_weights
    data = atlas('1,05-44,PI-1,ALPHA,A,DRUM,"1,250.125",CHINA,SHIP,AT BND,Ready',
                 ',05-044-PART 2,,,,,20,,,AT BND,Ready',
                 '2,05-008 (6 CONTAINERS),PI-2,Alpha,B,DRUMS,0.875,INDIA,SHIP,AT BND,READY',
                 '3,05-020,PI-3,Beta,B,FLEXI,13,INDIA,SHIP,AT BND,PAYMENT DONE',
                 project_ids: { "05-044" => 52 })
    assert_equal 2, data.paid_count
    assert_equal 3, data.lots.size
    assert_equal BigDecimal("1271"), data.weight
    assert_equal 1, data.customers.size
    assert_equal 1, data.packaging.size
    assert_equal 2, data.linked_count
    assert_equal "PI-1", data.lots[1]["pi"]
    assert_equal "05-044-PART2", data.lots[1]["lot_key"]
    assert_equal 2, data.project_stats["05-044"][:count]
    assert_equal 52, data.project_ids["05-044"]
    assert_equal "05-008", data.lots[2]["project_number"]
  end

  def test_reported_locations_and_payment_note_redaction
    data = atlas('1,05-002,A,ALPHA,A,DRUM,10,INDIA,SHIP,ON BOARD- NEAR BND,AZARGOUN',
                 '2,05-003,B,BETA,B,DRUM,10,CHINA,SHIP,AT BND,Vessel Name X- Sailed Out',
                 '3,05-004,C,ALPHA,A,DRUM,10,INDIA,SHIP,AT BND,Will be sailed out on 28-12-2026',
                 '4,05-005,D,ALPHA,A,DRUM,10,TANZANIA,VIA MERSIN,Sail Out On 13-12-2026,180000 USD Received- Awaiting balance payment',
                 '5,05-006,E,ALPHA,A,DRUM,10,CHINA,SHIP,Sail Out On 15-12-2026,',
                 'VESSEL SAILED BANDAR ABBAS',
                 '1,05-007,F,ALPHA,A,DRUM,10,COLOMBO,SHIP,,ETA Connecting Vessel At Sohar',
                 'CARGO AT Jebel Ali',
                 '1,05-008,G,ALPHA,A,DRUM,10,COLOMBO,SHIP,At Jebel Ali,Awaiting vessel')
    assert_equal %w[bnd_off bnd_sailed bnd_port mersin_sailed china_sailed sohar jebel_ali], data.lots.map { |r| r["location"] }
    assert_equal 2, data.stats_for(%w[bnd_port bnd_off])[:count]
    refute_includes data.lots[3]["display_note"], "180000"
  end

  def test_changes_compare_normalized_parts_and_payment_transition
    before = CargoCsv.parse(csv('1,05-44 PART 1,A,ALPHA,A,DRUM,10,INDIA,SHIP,AT BND,'))
    after = atlas('1,05-044-PART1,A,ALPHA,A,DRUM,10,INDIA,SHIP,AT JEBEL ALI,', previous_lots: before)
    assert_equal 1, after.changes.size
    location = after.changes.first[:fields].find { |field| field[:key] == "location" }
    assert_equal ["Bandar Abbas · Port", "Jebel Ali"], location.values_at(:before, :after)
    paid = CargoAtlas.new(lots: CargoCsv.parse(["PAYMENT HAS BEEN RECEIVED", HEADER,
      '1,05-044-PART1,A,ALPHA,A,DRUM,10,INDIA,SHIP,AT JEBEL ALI,'].join("\n")), previous_lots: before)
    assert_equal 0, paid.lots.size
    assert_equal :paid, paid.changes.first[:kind]
    assert_equal ["Open", "Not open · marked paid in CSV"], paid.changes.first[:fields].first.values_at(:before, :after)
  end

  def test_malformed_file_rejected_not_silently_truncated
    assert_raises(CargoCsv::ImportError) { CargoCsv.parse("not a manifest") }
    assert_raises(CargoCsv::ImportError) { CargoCsv.parse(csv('1,05-004,A,ALPHA,A,DRUM,no,INDIA,SHIP,AT BND,')) }
    assert_raises(CargoCsv::ImportError) { CargoCsv.parse(csv('1,,A,ALPHA,A,DRUM,10,INDIA,SHIP,AT BND,')) }
    assert_raises(CargoCsv::ImportError) { CargoCsv.parse("\xFF".b) }
  end

  def test_empty_and_project_scope
    assert_equal 0, CargoAtlas.new(lots: []).weight
    data = atlas('1,05-44,A,ALPHA,A,DRUM,10,INDIA,SHIP,AT BND,',
                 '2,05-005,B,BETA,A,DRUM,10,INDIA,SHIP,AT BND,', project: "05-044")
    assert_equal ["05-44"], data.lots.map { |lot| lot["project"] }
  end
end

class CargoChangeLogTest < Minitest::Test
  HEADER = CargoAtlasTest::HEADER

  def manifest(rows, section: "WAITING FOR PAYMENT FROM CUSTOMER")
    CargoCsv.parse(([section, HEADER] + rows).join("\n"))
  end

  def compare(previous, current, **options)
    CargoAtlas.new(lots: current, previous_lots: previous, **options)
  end

  def field(entry, key)
    entry.fetch(:fields).find { |f| f[:key] == key }
  end

  def test_reference_example_eta_change
    previous = manifest(["1,05-017,PI-17,SIGNIFY,A,DRUM,988.600,COLOMBO,SHIP,,ETA Connecting Vessel At Sohar 22-12-2026"],
                        section: "VESSEL SAILED BANDAR ABBAS")
    current = manifest(["1,05-017,PI-17,SIGNIFY,A,DRUM,988.6,COLOMBO,SHIP,,ETA Connecting Vessel At Sohar 27-12-2026- Delay"],
                       section: "VESSEL SAILED BANDAR ABBAS")
    result = compare(previous, current)
    entry = result.changes.fetch(0)
    assert_equal :updated, entry[:kind]
    assert_equal "SIGNIFY", entry[:customer]
    assert_equal BigDecimal("988.600"), entry[:weight]
    assert_equal ["note"], entry[:fields].map { |f| f[:key] }
    assert_equal ["ETA Connecting Vessel At Sohar 22-12-2026", "ETA Connecting Vessel At Sohar 27-12-2026- Delay"], field(entry, "note").values_at(:before, :after)
    assert_equal "Reported ETA moved 5 days later", field(entry, "note")[:hint]
    assert_equal 1, result.change_summary[:updated]
    assert_equal BigDecimal("988.6"), result.change_summary[:previous_weight]
  end

  def test_all_changed_fields_and_no_unchanged_field
    before = manifest(["1,05-014,PI-A,ROAD,A,DRUM,496.375,COLOMBO,CORVET,AT BND,READY TO SHIP-VESSEL IS IN BANDAR ABBAS"])
    after = manifest(["1,05-014,PI-B,ROAD,B,FLEXI,500,INDIA,BLUE,At Jebel Ali,cargo will be sailed out on 30-12-2026"])
    entry = compare(before, after).changes.first
    assert_equal ["location", "situation", "note", "weight", "pi", "product", "pack_group", "destination", "shipping"], entry[:fields].map { |f| f[:key] }
    assert_equal ["AT BND", "At Jebel Ali"], field(entry, "situation").values_at(:before, :after)
    assert_equal [BigDecimal("496.375"), BigDecimal("500")], field(entry, "weight").values_at(:before, :after)
    assert_equal ["CORVET", "BLUE"], field(entry, "shipping").values_at(:before, :after)
  end

  def test_open_lot_addition_removal_reopening_and_marked_paid
    before = manifest(["1,05-010,PI-10,A,A,DRUM,50,INDIA,SHIP,AT BND,",
                       "2,05-011,PI-11,A,A,DRUM,40,INDIA,SHIP,AT BND,",
                       "PAYMENT HAS BEEN RECEIVED",
                       "3,05-012,PI-12,A,A,DRUM,100,INDIA,SHIP,AT BND,"])
    after = manifest(["1,05-012,PI-12,A,A,DRUM,100,INDIA,SHIP,AT BND,",
                      "2,05-013,PI-13,A,A,DRUM,60,INDIA,SHIP,AT BND,",
                      "PAYMENT HAS BEEN RECEIVED",
                      "3,05-010,PI-10,A,A,DRUM,50,INDIA,SHIP,AT BND,"])
    result = compare(before, after)
    entries = result.changes.to_h { |entry| [entry[:project], entry] }
    assert_equal :paid, entries.fetch("05-010")[:kind]
    assert_equal :removed, entries.fetch("05-011")[:kind]
    assert_equal :reopened, entries.fetch("05-012")[:kind]
    assert_equal :added, entries.fetch("05-013")[:kind]
    assert_equal ["Open", "Not listed in snapshot"], field(entries.fetch("05-011"), "paid").values_at(:before, :after)
    assert_equal ["Not listed in snapshot", "Open"], field(entries.fetch("05-013"), "paid").values_at(:before, :after)
    assert_equal [2, 2, BigDecimal("90"), BigDecimal("160")], result.change_summary.values_at(:previous_count, :current_count, :previous_weight, :current_weight)
    assert_equal [1, 1, 1, 1], result.change_summary.values_at(:added, :reopened, :marked_paid, :removed)
  end

  def test_financial_amount_redaction_including_redacted_note_only_change
    previous = manifest(["1,05-034-PART1,PI-1,KAILJEE,A,DRUM,800,TANZANIA,SHIP,AT BND,180000 USD Received- Awaiting balance payment"])
    current = manifest(["1,05-034-PART1,PI-1,KAILJEE,A,DRUM,800,TANZANIA,SHIP,AT BND,190000 USD Received- Awaiting balance payment"])
    entry = compare(previous, current).changes.fetch(0)
    note = field(entry, "note")
    assert_equal ["Partial payment received · Balance pending"] * 2, note.values_at(:before, :after)
    assert_equal "Source note changed; financial details omitted.", note[:hint]
    refute_includes entry.inspect, "180000"
    refute_includes entry.inspect, "190000"
  end

  def test_duplicate_lots_are_matched_by_identity_not_order
    previous = manifest(["1,05-025,PI-1,A,A,DRUM,100,INDIA,SHIP,AT BND,Ready",
                         "2,05-025,PI-2,B,B,DRUM,200,INDIA,SHIP,AT BND,Ready"])
    current = manifest(["1,05-025,PI-2,B,B,DRUM,200,INDIA,SHIP,AT BND,Ready",
                        "2,05-025,PI-1,A,A,DRUM,110,INDIA,SHIP,AT BND,New note"])
    result = compare(previous, current)
    assert_equal 1, result.changes.size
    assert_equal "PI-1", result.changes.first[:pi]
    assert_equal ["note", "weight"], result.changes.first[:fields].map { |f| f[:key] }
    assert_equal 0, result.change_summary[:ambiguous]
  end

  def test_ambiguous_duplicates_show_both_sets_without_inventing_pairings
    previous = manifest(["1,05-026,,A,A,DRUM,100,INDIA,SHIP,AT BND,Old note 1",
                         "2,05-026,,A,A,DRUM,200,INDIA,SHIP,AT BND,Old note 2"])
    current = manifest(["1,05-026,,A,A,DRUM,110,INDIA,SHIP,At Jebel Ali,New note 1",
                        "2,05-026,,A,A,DRUM,210,INDIA,SHIP,At Jebel Ali,New note 2"])
    result = compare(previous, current)
    assert_equal 1, result.changes.size
    entry = result.changes.first
    assert_equal :ambiguous, entry[:kind]
    assert_equal 2, field(entry, "ambiguous")[:before].size
    assert_includes field(entry, "ambiguous")[:after].last, "New note 2"
    assert_equal 1, result.change_summary[:ambiguous]
    assert_equal 0, result.change_summary[:updated]
  end

  def test_no_false_changes_from_reordering_case_spacing_or_weight_format
    previous = manifest(["1,05-44 PART 1,PI-1,alpha,A,DRUM,100.00,INDIA,SHIP,AT BND,Vessel ETA 22-12-2026",
                         "2,05-044-PART2,PI-1,alpha,A,DRUM,200,INDIA,SHIP,AT BND,Ready"])
    current = manifest(["1,05-044 PART 2,PI-1,ALPHA,A,DRUMS,200.0,India,SHIP,at bnd,READY",
                        "2,05-044-PART1,PI-1,ALPHA,A,DRUMS,100,India,SHIP,at bnd,Vessel   ETA 22-12-2026"])
    assert_empty compare(previous, current).changes
  end

  def test_unchanged_paid_only_and_first_snapshot
    paid2 = manifest(["1,05-099,A,A,A,DRUM,100,INDIA,SHIP,AT BND,Updated"], section: "PAYMENT HAS BEEN RECEIVED")
    paid1 = manifest(["1,05-099,A,A,A,DRUM,90,INDIA,SHIP,AT BND,"], section: "PAYMENT HAS BEEN RECEIVED")
    assert_empty compare(paid1, paid2).changes
    first = CargoAtlas.new(lots: paid1)
    assert_nil first.change_summary
    assert_empty first.changes
  end

  def test_distinct_eta_milestone_is_not_reported_as_delay
    previous = manifest(["1,05-017,A,A,A,DRUM,100,INDIA,SHIP,AT BND,ETA Sohar 22-12-2026"])
    current = manifest(["1,05-017,A,A,A,DRUM,100,INDIA,SHIP,AT BND,ETA Mersin 27-12-2026"])
    assert_nil field(compare(previous, current).changes.first, "note")[:hint]
  end
end
