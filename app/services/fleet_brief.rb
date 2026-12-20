require "date"

# Read-only projection of the six imported datasets. No snapshots are changed.
# Shipment stages count VIN records, not PI planned quantities; carrier counts
# are distinct referenced trucks. Estimated milestones never prove an arrival.
class FleetBrief
  STAGES = {
    warehouse: { zone: "KHORGOS, CHINA", place: "Supplier warehouse", label: "Not picked up · Khorgos warehouses", marker: "Warehouses", color: "#4c5f78" },
    queue: { zone: "KHORGOS, CHINA", place: "Khorgos customs", label: "At Khorgos customs", marker: "Customs", color: "#a55714" },
    transit: { zone: "KHORGOS → SARAKHS", place: "In transit", label: "Nur Zholy to Sarakhs · in transit", marker: "In transit", color: "#215ed1" },
    iran: { zone: "SARAKHS, IRAN", place: "Arrived in Iran", label: "Arrived in Iran", marker: "Sarakhs · Iran", color: "#116b54" },
    unsettled: { zone: "IRAN · SALES", place: "Sold · not settled", label: "Sold, not fully settled", marker: "Awaiting payment", color: "#794b9a" },
    settled: { zone: "IRAN · SETTLEMENT", place: "Sold · fully settled", label: "Sold and fully settled", marker: "Fully paid", color: "#175d62" }
  }.freeze
  OPEN_STAGES = %i[warehouse queue transit].freeze
  STATUS_MAP = {
    "waiting for pickup" => :warehouse, "docs in process" => :warehouse,
    "docs process" => :warehouse, "documentation" => :warehouse,
    "awaiting pickup" => :warehouse, "at warehouse" => :warehouse,
    "warehouse" => :warehouse, "not picked up" => :warehouse,
    "in khorgos queue" => :queue, "khorgos queue" => :queue,
    "queued at khorgos" => :queue, "at khorgos customs" => :queue,
    "at khorgos" => :queue, "picked up" => :queue,
    "to sarakhs" => :transit, "in transit" => :transit,
    "en route to sarakhs" => :transit, "departed nur zholy" => :transit,
    "arrived nur zholy" => :transit, "exited khorgos" => :transit,
    "arrived sarakhs" => :iran, "arrived in sarakhs" => :iran,
    "arrived in iran" => :iran, "customs released" => :iran,
    "to destination" => :iran, "delivered" => :iran
  }.freeze

  attr_reader :project, :warehouses, :unclassified, :excluded, :project_records, :imported_at

  def initialize(snapshot:, project: nil, imported_at: nil)
    @project = project
    @imported_at = imported_at
    @report_date = imported_at ? imported_at.to_date : Date.today
    @project_records = rows(snapshot, 'CarProjects').to_h { |record| [identity(record.external_key), record] }
    @pis = rows(snapshot, 'PIs').to_h { |record| [identity(record.external_key), record.fields] }
    @trucks = rows(snapshot, 'Trucks').to_h { |record| [identity(record.external_key), record] }
    @deliveries = rows(snapshot, 'Deliveries').to_h { |record| [identity(record.external_key), record] }
    @cars = rows(snapshot, 'Cars').filter_map do |record|
      source = record.fields
      pi = @pis[identity(source['PI No.'])] || {}
      project_number = text(source['Project No.']) || text(pi['Project No.'])
      next if project && identity(project_number) != identity(project)
      {
        vin: record.external_key, project: project_number || 'Unassigned',
        supplier: text(pi['Supplier']) || 'Unknown supplier',
        truck: text(source['Truck']), delivery: text(source['Delivery']),
        model: [text(source['Brand']), text(source['Model'])].compact.join(' '),
        status: source['Status'], delivered: source['Delivered'], hold: source['Hold / Cancel'],
        owner: text(source['Owner']) || text(pi['Owner'])
      }
    end
    @cars = @cars.uniq { |car| identity(car[:vin]) }
    @groups = Hash.new { |hash, key| hash[key] = [] }
    @cars.each { |car| @groups[classify(car)] << car }
    @unclassified = @groups[:unknown]
    @excluded = @groups[:cancelled]
    @warehouses = @groups[:warehouse].group_by { |car| identity(car[:supplier]) }.values
      .map.with_index do |cars, index|
        { id: "warehouse-#{index}", name: cars.first[:supplier], detail: detail_for(cars, truck_unit: true) }
      end.sort_by { |warehouse| [-warehouse[:detail][:count], warehouse[:name].downcase] }
    @details = STAGES.keys.to_h do |stage|
      [stage, detail_for(@groups[stage], truck_unit: OPEN_STAGES.include?(stage))]
    end
  end

  def detail(stage)
    @details.fetch(stage)
  end

  def count(stage)
    return nil if %i[settled unsettled].include?(stage) && !settlement_available?
    detail(stage)[:count]
  end

  def settlement_available?
    # The current Cars CSV schema has no buyer payment/sales settlement column.
    # Supplier balance paid, SWIFT face amounts and physical delivery are not
    # evidence of a particular VIN's buyer payment status.
    false
  end

  def open_count
    OPEN_STAGES.sum { |stage| count(stage) }
  end

  def open_truck_count
    OPEN_STAGES.flat_map { |stage| detail(stage)[:trucks] }.map { |key| identity(key) }.uniq.size
  end

  def initial_stage
    return :transit if count(:transit).positive?
    OPEN_STAGES.find { |stage| count(stage).positive? } || :iran
  end

  def project_record(number)
    @project_records[identity(number)]
  end

  def status_summary
    @unclassified.group_by { |car| text(car[:status]) || 'No status' }.transform_values(&:size)
  end

  private

  def rows(snapshot, dataset)
    snapshot.fetch(dataset, [])
  end

  def text(value)
    value = value.to_s.strip
    value.empty? ? nil : value
  end

  def identity(value)
    value.to_s.strip.downcase
  end

  def status(value)
    identity(value).sub(/\A\d+(?:\s*[-.:_)\]]+\s*|\s+|(?=[[:alpha:]]))/, '').strip
  end

  def parsed_date(value)
    Date.iso8601(value.to_s)
  rescue ArgumentError
    nil
  end

  def past_date?(value)
    date = parsed_date(value)
    date && date <= @report_date
  end

  def actual?(record, column)
    record && !record.estimated?(column) && past_date?(record.fields[column])
  end

  def classify(car)
    state = status(car[:status])
    return :cancelled if %w[cancel cancelled canceled].include?(state) || %w[cancel cancelled canceled].include?(identity(car[:hold]))
    # The explicit vehicle status drives the existing Cars register. A stale
    # truck milestone must not silently move a VIN to a different stage.
    stage = STATUS_MAP[state]
    return stage if stage

    truck = @trucks[identity(car[:truck])]
    delivery = @deliveries[identity(car[:delivery])]
    return :iran if past_date?(car[:delivered]) || actual?(delivery, 'Delivered') ||
      actual?(delivery, 'Departed Sarakhs')
    truck_stage = STATUS_MAP[status(truck&.fields&.fetch('Status', nil))]
    return truck_stage if truck_stage
    return :iran if actual?(truck, 'Arrived Sarakhs') || actual?(truck, 'Customs Released')
    return :transit if actual?(truck, 'Departed Nur Zholy') || actual?(truck, 'Arrived Nur Zholy') ||
      actual?(truck, 'Exited Khorgos')
    return :queue if actual?(truck, 'Queued at Khorgos') || actual?(truck, 'Picked Up')
    :unknown
  end

  def sort_counts(counts)
    counts.sort_by { |name, count| [-count, name.to_s.downcase] }
  end

  def detail_for(cars, truck_unit:)
    # A truck spanning two projects is counted once, with a combined project
    # label. Unassigned vehicles remain visible and are never invented trucks.
    trucks = cars.select { |car| car[:truck] }.group_by { |car| identity(car[:truck]) }
    truck_keys = trucks.values.map { |vehicles| vehicles.first[:truck] }.sort
    if truck_unit
      project_counts = trucks.values.group_by { |load| load.map { |car| car[:project] }.uniq.sort.join(' / ') }.transform_values(&:size)
      model_counts = trucks.values.group_by do |load|
        models = load.group_by { |car| text(car[:model]) || 'Unspecified model' }.transform_values(&:size)
        model_label = if models.size == 1
          models.keys.first
        else
          sort_counts(models).map { |name, quantity| "#{quantity} #{name}" }.join(' + ')
        end
        company = text(@trucks[identity(load.first[:truck])]&.fields&.fetch('Transport Company', nil))
        [company, model_label].compact.join(' · ')
      end.transform_values(&:size)
    else
      project_counts = cars.group_by { |car| car[:project] }.transform_values(&:size)
      model_counts = cars.group_by { |car| text(car[:model]) || 'Unspecified model' }.transform_values(&:size)
    end
    # Only dates explicitly marked as estimated are shown as ETAs.
    estimates = truck_keys.filter_map do |key|
      truck = @trucks[identity(key)]
      parsed_date(truck.fields['Arrived Sarakhs']) if truck && truck.estimated?('Arrived Sarakhs')
    end
    { count: cars.size, trucks: truck_keys, projects: sort_counts(project_counts), models: sort_counts(model_counts),
      estimated_arrivals: estimates.tally.sort_by(&:first),
      missing_estimates: truck_keys.size - estimates.size,
      without_truck: cars.count { |car| !car[:truck] }, unit: truck_unit ? 'trucks' : 'vehicles' }
  end
end
