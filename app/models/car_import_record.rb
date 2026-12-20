require 'csv'
require 'json'
require 'date'
require 'bigdecimal'
require 'time'
require 'zlib'

class CarImportRecord < ApplicationRecord
  class ImportError < StandardError; end

  HEADERS = {
    'PIs' => 'Project No.|PI No.|PI Date|Owner|Supplier|Cars|Inspected|Car Advance Paid|Export Docs Ready|Car Balance Paid|On Trucks|Delivered|Next Step|Notes|Estimated Dates',
    'Trucks' => 'Truck|Status|Next Step|Transport Company|Cars|Contract Signed|Transport Advance Paid|Picked Up|Queued at Khorgos|Exited Khorgos|Arrived Nur Zholy|Departed Nur Zholy|Arrived Sarakhs|Inspected at Sarakhs|Issues|Open Incidents|Transport Balance Paid|Customs Declared|Customs Released|Queue Days|Khorgos to Sarakhs Days|Notes|Estimated Dates',
    'Deliveries' => 'Delivery|Status|Transport Company|Destination|Cars|Departed Sarakhs|Delivered|Days|Notes|Estimated Dates',
    'Cars' => 'VIN|Brand|Model|Color|PI No.|Project No.|Owner|Truck|Delivery|Status|Supplier Check|Supplier Media|Sarakhs Check|Sarakhs Media|Destination|Delivered|Final Check|Open Incidents|Hold / Cancel|Notes',
    'Events' => 'Date|Time|Truck|VIN|PI No.|Location|Event Type|Description|Action Needed|Action Done|Estimated Dates',
    'Incidents' => 'Date Found|VIN|Car|Truck|Where|Type|Details|Responsible|Agreed Deduction $|Status|Closed Date|Notes|Estimated Dates'
  }.transform_values { |v| v.split('|').freeze }.freeze

  KEYS = { 'PIs' => 'PI No.', 'Trucks' => 'Truck', 'Deliveries' => 'Delivery', 'Cars' => 'VIN' }.freeze
  DATES = {
    'PIs' => ['PI Date', 'Car Advance Paid', 'Export Docs Ready', 'Car Balance Paid'],
    'Trucks' => ['Contract Signed', 'Transport Advance Paid', 'Picked Up', 'Queued at Khorgos', 'Exited Khorgos', 'Arrived Nur Zholy', 'Departed Nur Zholy', 'Arrived Sarakhs', 'Inspected at Sarakhs', 'Transport Balance Paid', 'Customs Declared', 'Customs Released'],
    'Deliveries' => ['Departed Sarakhs', 'Delivered'], 'Cars' => ['Delivered'],
    'Events' => ['Date'], 'Incidents' => ['Date Found', 'Closed Date']
  }.freeze
  INTS = {
    'PIs' => ['Cars', 'Inspected', 'On Trucks', 'Delivered'],
    'Trucks' => ['Cars', 'Issues', 'Open Incidents', 'Queue Days', 'Khorgos to Sarakhs Days'],
    'Deliveries' => ['Cars', 'Days'], 'Cars' => ['Open Incidents']
  }.freeze
  LINKS = {
    'Cars' => { 'PI No.' => 'PIs', 'Truck' => 'Trucks', 'Delivery' => 'Deliveries' },
    'Events' => { 'PI No.' => 'PIs', 'Truck' => 'Trucks', 'VIN' => 'Cars' },
    'Incidents' => { 'Truck' => 'Trucks', 'VIN' => 'Cars' }
  }.freeze

  scope :current, -> { where(active: true) }
  scope :pis, -> { where(dataset: 'PIs') }
  scope :car_projects, -> { where(dataset: 'CarProjects') }
  has_many :project_swifts, class_name: 'Swift', foreign_key: :car_project_id,
           inverse_of: :car_project, dependent: :restrict_with_error

  # Numeric prefixes control display order, not status meaning.
  STATUS_PREFIX = /\A(\d+)(?:\s*[-.:_)\]]+\s*|\s+|(?=[[:alpha:]]))/
  STATUS_COLORS = {
    'delivered' => '#15976b', 'waiting for pickup' => '#d89b34',
    'to destination' => '#4672ca', 'docs in process' => '#9373c6',
    'in khorgos queue' => '#c76b45', 'to sarakhs' => '#168e9d',
    'customs released' => '#15976b', 'closed' => '#15976b'
  }.freeze
  EXTRA_COLORS = %w[#64748b #db7093 #6366f1 #84a52c #d97706 #0891b2 #be185d #7c3aed #475569 #0d9488].freeze
  FALLBACK_ORDER = ['docs in process', 'waiting for pickup', 'in khorgos queue', 'to sarakhs', 'customs released', 'to destination', 'delivered'].freeze

  def self.status_value(value)
    value.to_s.strip.presence || 'Unknown'
  end

  def self.status_name(value)
    status_value(value).sub(STATUS_PREFIX, '').strip.downcase
  end

  def self.status_sort_key(value)
    text = status_value(value)
    prefix = text.match(STATUS_PREFIX)
    return [0, prefix[1].to_i, text.downcase] if prefix

    [1, FALLBACK_ORDER.index(status_name(text)) || FALLBACK_ORDER.size, text.downcase]
  end

  def self.delivered_status?(value)
    FleetBrief.delivery_completed?(value)
  end

  def self.status_color(value)
    name = status_name(value)
    stage = FleetBrief.status_stage(value)
    return FleetBrief::STAGES.fetch(stage)[:color] if FleetBrief::SALE_STAGES.include?(stage)
    STATUS_COLORS.fetch(name) { EXTRA_COLORS[Zlib.crc32(name) % EXTRA_COLORS.size] }
  end

  def self.last_import_at(snapshot)
    value = snapshot.fetch('meta', []).first&.fields&.fetch('imported_at', nil)
    Time.iso8601(value).in_time_zone if value.present?
  rescue ArgumentError, TypeError
    nil
  end

  def self.identity(value)
    value.to_s.strip.downcase
  end

  # Include inactive records so a returning project or PI keeps its original ID.
  # Never delete keyed records; missing rows are archived.
  def self.sync_rows!(name, rows)
    scope = where(dataset: name)
    existing = scope.to_a.group_by { |record| identity(record.external_key) }
    if existing.any? { |_, records| records.size > 1 }
      raise ImportError, "#{name}: ambiguous existing keys; resolve duplicates before importing"
    end
    existing.transform_values!(&:first)

    rows.each do |key, values|
      record = existing.delete(identity(key)) || scope.new(external_key: key)

      # Moving a PI to a different project would move its financial history.
      if name == 'PIs' && record.persisted? &&
         identity(record.fields['Project No.']) != identity(values['Project No.']) &&
         PaymentOrder.exists?(car_pi_id: record.id)
        raise ImportError, "PI #{key}: project changed while payment orders are attached; review manually"
      end

      record.assign_attributes(external_key: key, payload: JSON.generate(values), active: true)
      record.save! if record.new_record? || record.changed?
    end

    scope.where(id: existing.values.map(&:id), active: true)
         .update_all(active: false, updated_at: Time.current)
  end

  def self.sync_car_projects!(parsed)
    numbers = %w[PIs Cars].flat_map do |name|
      parsed.fetch(name).filter_map { |_, values| values['Project No.'].presence }
    end.uniq
    sync_rows!('CarProjects', numbers.map { |number| [number, { 'Project No.' => number }] })
  end

  # Use PI quantities, plus vehicle statuses where available. Do not hide a
  # pending PI just because its text says Done or its Next Step is blank.
  def self.next_actions(snapshot)
    pis = snapshot.fetch('PIs', [])
    cars = snapshot.fetch('Cars', [])
    pi_groups = pis.group_by { |r| r.fields['Project No.'] }
    cars_by_pi = cars.group_by { |r| r.fields['PI No.'] }
    cars_by_project = cars.group_by { |r| r.fields['Project No.'] }
    projects = snapshot.fetch('CarProjects', []).map(&:external_key)
    numbers = (projects + pi_groups.keys + cars_by_project.keys).uniq

    numbers.sort_by(&:to_s).reverse.filter_map do |number|
      records = pi_groups.fetch(number, [])
      actions = records.filter_map do |pi|
        f = pi.fields
        vehicles = cars_by_pi.fetch(pi.external_key, [])
        planned = f['Cars'].to_i
        delivered = f['Delivered'].to_i
        finished = planned.positive? && delivered >= planned &&
                   vehicles.all? { |v| delivered_status?(v.fields['Status']) }
        next if finished

        step = f['Next Step'].to_s.strip
        step = 'No next step recorded' if step.empty?
        if step.match?(/\Adone\b/i)
          step = 'Review completion: CSV next step says Done but delivery counts/statuses are incomplete'
        end
        [pi.external_key, step]
      end

      unassigned = cars_by_project.fetch(number, []).select { |v| v.fields['PI No.'].blank? }
      if unassigned.any? { |v| !delivered_status?(v.fields['Status']) }
        actions << [nil, 'Review vehicles without a PI']
      elsif records.empty? && cars_by_project.fetch(number, []).empty?
        actions << [nil, 'No PI or vehicle records available']
      end
      next if actions.empty?

      [number, actions]
    end
  end

  def fields
    JSON.parse(payload)
  end

  def estimated?(key)
    fields['Estimated Dates'].to_s.split(';').map(&:strip).include?(key)
  end

  def pi_label
    "#{fields['Project No.']} · #{fields['PI No.']}"
  end

  def self.snapshot
    current.order(:id).to_a.group_by(&:dataset)
  end

  def self.parse_file(name, file)
    raise ImportError, "Missing #{name}.csv" unless file.respond_to?(:read) && file.respond_to?(:original_filename)
    raise ImportError, "Expected #{name}.csv" unless file.original_filename == "#{name}.csv"
    file.rewind
    raw = file.read(10 * 1024 * 1024 + 1).to_s
    raise ImportError, "#{name}.csv exceeds 10 MB" if raw.bytesize > 10 * 1024 * 1024
    raw = raw.force_encoding('UTF-8')
    raise ImportError, "#{name}.csv is not UTF-8" unless raw.valid_encoding?
    rows = CSV.parse(raw.delete_prefix("\uFEFF"))
    expected = HEADERS.fetch(name)
    raise ImportError, "#{name}.csv: incorrect headers/order" unless rows.shift == expected
    seen = {}
    rows.map.with_index(2) do |row, line|
      error = ->(message) { raise ImportError, "#{name}.csv row #{line}: #{message}" }
      error.call('incorrect column count') unless row.length == expected.length
      values = expected.zip(row).to_h.transform_values { |v| v.nil? || v.strip.empty? ? nil : v }
      identifier_columns = [KEYS[name], 'Project No.', *LINKS.fetch(name, {}).keys].compact.uniq
      identifier_columns.each do |column|
        values[column] = values[column].strip if values[column].is_a?(String)
      end
      DATES.fetch(name).each do |column|
        v = values[column]
        next unless v
        error.call("invalid #{column}") unless v.match?(/\A\d{4}-\d{2}-\d{2}\z/) && Date.valid_date?(*v.split('-').map(&:to_i))
      end
      INTS.fetch(name, []).each do |column|
        v = values[column]
        next unless v
        error.call("invalid #{column}") unless v.match?(/\A\d+\z/)
        values[column] = v.to_i
      end
      if (v = values['Time']) && !v.match?(/\A(?:[01]\d|2[0-3]):[0-5]\d\z/)
        error.call('invalid Time')
      end
      if (v = values['Agreed Deduction $'])
        error.call('invalid Agreed Deduction $') unless v.match?(/\A[+-]?\d+(?:\.\d+)?\z/) && BigDecimal(v).finite?
      end
      estimates = values['Estimated Dates'].to_s.split(';').map(&:strip).reject(&:empty?)
      error.call('unknown estimated date column') unless (estimates - DATES.fetch(name)).empty?
      key = KEYS[name] ? values[KEYS[name]] : (line - 1).to_s
      error.call('missing unique key') if key.nil? || key.empty?
      error.call('key exceeds 191 characters') if key.length > 191
      error.call('duplicate key') if seen[key.downcase]
      seen[key.downcase] = true
      [key, values]
    end
  rescue CSV::MalformedCSVError => e
    raise ImportError, "#{name}.csv: #{e.message}"
  end

  def self.parse_snapshot(files)
    parsed = HEADERS.keys.to_h { |name| [name, parse_file(name, files[name])] }
    keysets = parsed.transform_values { |rows| rows.to_h }
    LINKS.each do |source, links|
      parsed[source].each do |key, fields|
        links.each do |column, target|
          value = fields[column]
          next unless value
          raise ImportError, "#{source} #{key}: #{column} #{value} not found in #{target}" unless keysets[target].key?(value)
        end
      end
    end
    parsed['Cars'].each do |key, car|
      pi = keysets['PIs'][car['PI No.']]
      if pi && car['Project No.'] && pi['Project No.'] != car['Project No.']
        raise ImportError, "Cars #{key}: project differs from PI project"
      end
    end
    project_numbers = %w[PIs Cars].flat_map do |name|
      parsed.fetch(name).filter_map { |_, fields| fields['Project No.'] }
    end.uniq
    raise ImportError, 'Project No. exceeds 191 characters' if project_numbers.any? { |n| n.length > 191 }
    raise ImportError, 'Conflicting project number capitalization' if project_numbers.map(&:downcase).uniq.size != project_numbers.size
    parsed
  end

  def self.import!(files, user:)
    raise ImportError, 'Car access required' unless user.car_access?
    parsed = parse_snapshot(files)
    transaction do
      meta = lock.find_by!(dataset: 'meta', external_key: 'snapshot')
      parsed.each do |name, rows|
        # Events and Incidents have no identity; their row-number slots are
        # refreshed as a snapshot, without deleting rows. Do not link finance to them.
        sync_rows!(name, rows)
      end
      sync_car_projects!(parsed)
      meta.update!(payload: JSON.generate({ 'imported_at' => Time.current.iso8601, 'user_id' => user.id, 'counts' => parsed.transform_values(&:size) }))
    end
    parsed.transform_values(&:size)
  end
end
