# Standalone: ruby test/services/fleet_brief_test.rb
require "minitest/autorun"
require_relative "../../app/services/fleet_brief"

class FleetBriefTest < Minitest::Test
  Record = Struct.new(:external_key, :fields) do
    def estimated?(column)
      fields.fetch("Estimated Dates", "").split(";").map(&:strip).include?(column)
    end
  end

  def record(key, **data)
    Record.new(key, data.transform_keys(&:to_s))
  end

  def snapshot
    {
      "PIs" => [record("PI-A", "Project No." => "SF 042", "Supplier" => "Alpha"),
                record("PI-B", "Project No." => "SF 052", "Supplier" => "Beta")],
      "CarProjects" => [record("SF 042"), record("SF 052")],
      "Trucks" => [
        record("T1", "Status" => "2 - In Khorgos queue", "Picked Up" => "2026-12-18"),
        record("T2", "Status" => "2 - In Khorgos queue"),
        record("T3", "Transport Company" => "BLE", "Status" => "3 - To Sarakhs", "Arrived Sarakhs" => "2026-12-25", "Estimated Dates" => "Arrived Sarakhs"),
        record("T4", "Status" => "3 - To Sarakhs", "Arrived Sarakhs" => "2026-12-19")
      ],
      "Cars" => [
        record("VIN1", "PI No." => "PI-A", "Truck" => "T1", "Status" => "1. Waiting for pickup", "Brand" => "Toyota", "Model" => "Corolla"),
        record("VIN2", "PI No." => "PI-A", "Truck" => "T1", "Status" => "Waiting for pickup", "Brand" => "Toyota", "Model" => "Corolla"),
        record("VIN3", "PI No." => "PI-B", "Truck" => "T2", "Status" => "In Khorgos queue", "Brand" => "Toyota", "Model" => "Cross"),
        record("VIN4", "PI No." => "PI-A", "Truck" => "T3", "Status" => "To Sarakhs", "Brand" => "Toyota", "Model" => "RAV4"),
        record("VIN5", "PI No." => "PI-B", "Truck" => "T3", "Status" => "To Sarakhs", "Brand" => "Changan", "Model" => "CS55"),
        record("VIN6", "PI No." => "PI-B", "Truck" => "T4", "Status" => "Arrived Sarakhs", "Brand" => "Toyota", "Model" => "RAV4"),
        record("VIN7", "Project No." => "SF 042", "Status" => "Delivered"),
        record("VIN8", "Project No." => "SF 042", "Status" => "Mystery status"),
        record("VIN9", "Project No." => "SF 042", "Status" => "Cancelled"),
        record("VIN10", "PI No." => "PI-B", "Status" => "Waiting for pickup")
      ]
    }
  end

  def test_vehicle_and_unique_carrier_counts
    data = FleetBrief.new(snapshot: snapshot)
    assert_equal [3, 1, 2, 2], %i[warehouse queue transit iran].map { |stage| data.count(stage) }
    assert_equal 6, data.open_count
    assert_equal 3, data.open_truck_count
    assert_equal 1, data.unclassified.size
    assert_equal 1, data.excluded.size
    assert_equal 1, data.detail(:warehouse)[:without_truck]
    assert_equal :transit, data.initial_stage
  end

  def test_combined_projects_and_mixed_loads_do_not_double_count_truck
    data = FleetBrief.new(snapshot: snapshot)
    assert_equal [["SF 042 / SF 052",1]], data.detail(:transit)[:projects]
    assert_equal [["BLE · 1 Changan CS55 + 1 Toyota RAV4",1]], data.detail(:transit)[:models]
    assert_equal ["T3"], data.detail(:transit)[:trucks]
    assert_equal [[Date.new(2026, 12, 25), 1]], data.detail(:transit)[:estimated_arrivals]
    assert_equal 0, data.detail(:transit)[:missing_estimates]
  end

  def test_project_and_warehouse_scopes
    data = FleetBrief.new(snapshot: snapshot, project: "sf 042")
    assert_equal [2,0,1,1], %i[warehouse queue transit iran].map { |stage| data.count(stage) }
    assert_equal ["Alpha"], data.warehouses.map { |warehouse| warehouse[:name] }
    assert_equal 2, data.warehouses.first[:detail][:count]
    assert_equal 1, data.unclassified.size
    assert_equal "SF 042", data.project_record("sf 042").external_key
  end

  def test_settlement_is_not_inferred_from_delivered_or_supplier_balance
    data = FleetBrief.new(snapshot: snapshot)
    assert_equal 0, data.count(:settled)
    assert_equal 0, data.count(:unsettled)
    assert_equal 2, data.arrival_without_sale_count
    assert_equal 2, data.count(:iran)
  end

  def test_empty_snapshot_and_estimated_arrival
    data = FleetBrief.new(snapshot: {})
    assert_equal 0, data.open_count
    assert_equal 0, data.open_truck_count
    assert_equal :iran, data.initial_stage
    assert_empty data.warehouses
    data = FleetBrief.new(snapshot: snapshot)
    assert_includes data.detail(:transit)[:trucks], "T3"
    refute_includes data.detail(:transit)[:trucks], "T4"
  end
  def test_explicit_vin_status_has_priority_over_stale_truck_milestones
    data = FleetBrief.new(snapshot: snapshot, imported_at: Time.new(2026, 12, 20))
    assert_includes data.detail(:warehouse)[:trucks], "T1"
    refute_includes data.detail(:queue)[:trucks], "T1"
  end

  def test_unknown_status_uses_only_confirmed_past_milestone
    rows = {
      "Trucks" => [
        record("T1", "Arrived Sarakhs" => "2026-12-19"),
        record("T2", "Arrived Sarakhs" => "2026-12-25"),
        record("T3", "Arrived Sarakhs" => "2026-12-19", "Estimated Dates" => "Arrived Sarakhs")
      ],
      "Cars" => [record("VIN1", "Truck" => "T1"), record("VIN2", "Truck" => "T2"), record("VIN3", "Truck" => "T3")]
    }
    data = FleetBrief.new(snapshot: rows, imported_at: Time.new(2026, 12, 20))
    assert_equal 1, data.count(:iran)
    assert_equal 2, data.unclassified.size
  end

  OFFICIAL_STATUSES = {
    "1- Purchased, not inspected" => :warehouse,
    "2- Inspected, car advance not paid" => :warehouse,
    "3- Advance paid, waiting for export docs" => :warehouse,
    "4- Docs ready, car balance not paid" => :warehouse,
    "5- Balance paid, waiting for pickup" => :warehouse,
    "6- Picked up, in Khorgos queue" => :queue,
    "7- At Nur Zholy, waiting to leave for Sarakhs" => :transit,
    "8- On the road to Sarakhs" => :transit,
    "9- At Sarakhs" => :iran,
    "10- On the way to destination" => :iran,
    "11- Delivered" => :iran,
    "14- Sold, not settled" => :unsettled,
    "15- Sold and settled" => :settled
  }.freeze

  def test_every_official_csv_status_and_bare_code
    OFFICIAL_STATUSES.each do |label, stage|
      assert_equal stage, FleetBrief.status_stage(label), label
      assert_equal stage, FleetBrief.status_stage(label.split("-").first), label
    end
    assert_equal :warehouse, FleetBrief.status_stage("  3 – ADVANCE PAID,  waiting for export docs  ")
    assert_equal :unsettled, FleetBrief.status_stage("۱۴- فروخته‌شده تسويه نشده")
    assert_equal :settled, FleetBrief.status_stage("۱۵- فروخته شده، تسویه شده")
    assert_equal :unsettled, FleetBrief.status_stage("14 - Sold, not settled")
    assert_equal :settled, FleetBrief.status_stage("15 - Sold · fully settled")
    assert_equal :settled, FleetBrief.status_stage("15- Sold and settled")
    assert_nil FleetBrief.status_stage("12")
    assert_nil FleetBrief.status_stage("13")
  end

  def test_all_stages_use_the_same_live_vins_and_sale_is_subset_of_arrivals
    data = snapshot
    data["Cars"] = OFFICIAL_STATUSES.keys.each_with_index.map do |label, i|
      record("V#{i + 1}", "PI No." => i.even? ? "PI-A" : "PI-B",
             "Truck" => "T4", "Status" => label, "Delivered" => "2026-12-19")
    end
    # Unknown explicit codes must stay unclassified even with linked dates and
    # carrier statuses. A repeated VIN must not inflate counts.
    data["Cars"] += [
      data["Cars"].first,
      record("Vunknown12", "Truck" => "T4", "Status" => "12- Not defined"),
      record("Vunknown13", "Truck" => "T4", "Status" => "13"),
      record("VCANCEL", "Truck" => "T4", "Status" => "8- On the road to Sarakhs", "Hold / Cancel" => "Cancelled")
    ]
    fleet = FleetBrief.new(snapshot: data, imported_at: Time.new(2026, 12, 20))
    assert_equal [5, 1, 2, 5, 1, 1], FleetBrief::STAGES.keys.map { |stage| fleet.count(stage) }
    assert_equal 8, fleet.open_count
    assert_equal 3, fleet.arrival_without_sale_count
    assert_equal 2, fleet.unclassified.size
    assert_equal 1, fleet.excluded.size
    assert_equal %w[v9 v10 v11 v12 v13], fleet.vehicle_keys(:iran)
    assert_equal %w[v12], fleet.vehicle_keys(:unsettled)
    assert_equal %w[v13], fleet.vehicle_keys(:settled)
    assert_equal %w[v1 v3 v5], fleet.vehicle_keys(:warehouse, supplier: "alpha")
    FleetBrief::STAGES.keys.each do |stage|
      assert_equal fleet.count(stage), fleet.vehicle_keys(stage).size
      assert_equal fleet.count(stage), fleet.detail(stage)[:statuses].sum { |_, quantity| quantity }
    end
    scoped = FleetBrief.new(snapshot: data, project: "sf 042", imported_at: Time.new(2026, 12, 20))
    assert_equal [3,0,1,3,0,1], FleetBrief::STAGES.keys.map { |stage| scoped.count(stage) }
    assert_equal %w[v9 v11 v13], scoped.vehicle_keys(:iran)
    assert_empty scoped.vehicle_keys(:unsettled)
  end

  def test_old_delivery_metrics_keep_sold_vehicles_completed
    assert FleetBrief.delivery_completed?("11- Delivered")
    assert FleetBrief.delivery_completed?("14- Sold, not settled")
    assert FleetBrief.delivery_completed?("15- Sold and settled")
    refute FleetBrief.delivery_completed?("9- At Sarakhs")
    refute FleetBrief.delivery_completed?("10- On the way to destination")
    refute FleetBrief.delivery_completed?("13")
  end

  def test_truck_cannot_imply_a_buyer_sale
    rows = { "Trucks" => [record("T1", "Status" => "15- فروخته شده تسویه شده")],
             "Cars" => [record("V1", "Truck" => "T1")] }
    fleet = FleetBrief.new(snapshot: rows)
    assert_equal 0, fleet.count(:settled)
    assert_equal 1, fleet.unclassified.size
  end

end
