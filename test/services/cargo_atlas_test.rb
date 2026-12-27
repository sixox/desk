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
    assert_includes after.changes.first[:detail], "Port → Jebel Ali"
    paid = CargoAtlas.new(lots: CargoCsv.parse(["PAYMENT HAS BEEN RECEIVED", HEADER,
      '1,05-044-PART1,A,ALPHA,A,DRUM,10,INDIA,SHIP,AT JEBEL ALI,'].join("\n")), previous_lots: before)
    assert_equal 0, paid.lots.size
    assert_includes paid.changes.first[:detail], "Payment received"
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
