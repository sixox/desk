require "set"

class CarsController < ApplicationController
  before_action :authenticate_user!
  before_action :require_car_access
  before_action :require_import_access, only: [:import]

  COLUMNS = {
    'PIs' => ['Project No.', 'PI No.', 'Owner', 'Supplier', 'Cars', 'Delivered', 'Next Step'],
    'Cars' => ['VIN', 'Brand', 'Model', 'Color', 'PI No.', 'Truck', 'Delivery', 'Status'],
    'Trucks' => ['Truck', 'Status', 'Transport Company', 'Cars', 'Next Step', 'Arrived Sarakhs', 'Customs Released'],
    'Deliveries' => ['Delivery', 'Status', 'Transport Company', 'Destination', 'Cars', 'Delivered'],
    'Events' => ['Date', 'Time', 'Truck', 'VIN', 'PI No.', 'Event Type', 'Description'],
    'Incidents' => ['Date Found', 'VIN', 'Truck', 'Type', 'Details', 'Status', 'Agreed Deduction $']
  }.freeze

  def index
    @snapshot = CarImportRecord.snapshot
    if fleet_view?
      @fleet = FleetBrief.new(snapshot: @snapshot, imported_at: CarImportRecord.last_import_at(@snapshot))
      return render :fleet
    end
    @tab = (['Projects'] + CarImportRecord::HEADERS.keys).include?(params[:tab]) ? params[:tab] : 'Projects'
    @project = params[:project].to_s.presence
    @pi = params[:pi].to_s.presence
    @query = params[:search].to_s.strip
    @status = params[:status].to_s.presence
    all_pis = @snapshot.fetch('PIs', [])
    @project_records = @snapshot.fetch('CarProjects', []).index_by(&:external_key)
    @project_names = @project_records.keys.sort.reverse
    @archived_projects = CarImportRecord.car_projects.where(active: false).order(external_key: :desc).to_a
    pis = all_pis.select { |r| (!@project || r.fields['Project No.'] == @project) && (!@pi || r.external_key == @pi) }
    pi_keys = pis.map(&:external_key)
    vehicles = @snapshot.fetch('Cars', [])
    if @project || @pi
      vehicles = vehicles.select do |r|
        pi_keys.include?(r.fields['PI No.']) || (!@pi && r.fields['PI No.'].blank? && r.fields['Project No.'] == @project)
      end
    end
    @filtered = @snapshot.dup
    @filtered['PIs'] = pis
    @filtered['Cars'] = vehicles
    if @project || @pi
      vins = vehicles.map(&:external_key).to_set
      trucks = vehicles.filter_map { |r| r.fields['Truck'] }.to_set
      deliveries = vehicles.filter_map { |r| r.fields['Delivery'] }.to_set
      @filtered['Trucks'] = @snapshot.fetch('Trucks', []).select { |r| trucks.include?(r.external_key) }
      @filtered['Deliveries'] = @snapshot.fetch('Deliveries', []).select { |r| deliveries.include?(r.external_key) }
      %w[Events Incidents].each do |name|
        @filtered[name] = @snapshot.fetch(name, []).select do |r|
          f = r.fields
          vins.include?(f['VIN']) || trucks.include?(f['Truck']) || pi_keys.include?(f['PI No.'])
        end
      end
    end
    if @tab == 'Projects'
      projects = pis.group_by { |r| r.fields['Project No.'] }
      unless @pi
        @project_names.each do |number|
          projects[number] ||= [] if !@project || @project == number
        end
      end
      projects = projects.select do |name, records|
        ([name] + records.flat_map { |r| r.fields.values }).join(' ').downcase.include?(@query.downcase) ||
          vehicles.any? { |v| v.fields['Project No.'] == name && v.fields.values.join(' ').downcase.include?(@query.downcase) }
      end if @query.present?
      @projects = Kaminari.paginate_array(projects.sort_by { |name, _| name.to_s }.reverse).page(params[:page]).per(12)
    else
      @columns = COLUMNS.fetch(@tab)
      records = @filtered.fetch(@tab, [])
      records = filter_fleet_stage(records, project: @project)
      records = filter_and_sort_statuses(records)
      records = records.select { |r| r.fields.values.join(' ').downcase.include?(@query.downcase) } if @query.present?
      @records = Kaminari.paginate_array(records).page(params[:page]).per(30)
      if @tab == 'PIs'
        base = visible_payment_orders
        @linked_pos = base.where(car_pi_id: @records.map(&:id)).order(created_at: :desc).group_by(&:car_pi_id)
      end
    end
  end

  def show
    @car_project = CarImportRecord.car_projects.find(params[:id])
    @project_number = @car_project.external_key
    @snapshot = CarImportRecord.snapshot
    if fleet_view? && @car_project.active?
      @fleet = FleetBrief.new(snapshot: @snapshot, project: @project_number, imported_at: CarImportRecord.last_import_at(@snapshot))
      return render :fleet
    end
    @project_pis = @snapshot.fetch('PIs', []).select do |record|
      CarImportRecord.identity(record.fields['Project No.']) == CarImportRecord.identity(@project_number)
    end
    pi_keys = @project_pis.map(&:external_key).to_set
    @vehicles = @snapshot.fetch('Cars', []).select do |record|
      f = record.fields
      pi_keys.include?(f['PI No.']) || (f['PI No.'].blank? && f['Project No.'] == @project_number)
    end
    vins = @vehicles.map(&:external_key).to_set
    truck_keys = @vehicles.filter_map { |r| r.fields['Truck'].presence }.to_set
    delivery_keys = @vehicles.filter_map { |r| r.fields['Delivery'].presence }.to_set
    @trucks = @snapshot.fetch('Trucks', []).select { |r| truck_keys.include?(r.external_key) }
    @deliveries = @snapshot.fetch('Deliveries', []).select { |r| delivery_keys.include?(r.external_key) }
    related = lambda do |record|
      f = record.fields
      if f['VIN'].present? || f['PI No.'].present?
        vins.include?(f['VIN']) || pi_keys.include?(f['PI No.'])
      else
        truck_keys.include?(f['Truck'])
      end
    end
    @events = @snapshot.fetch('Events', []).select(&related).sort_by { |r| [r.fields['Date'].to_s, r.fields['Time'].to_s] }.reverse
    @incidents = @snapshot.fetch('Incidents', []).select(&related).sort_by { |r| r.fields['Date Found'].to_s }.reverse
    @datasets = { 'PIs' => @project_pis, 'Cars' => @vehicles, 'Trucks' => @trucks,
                  'Deliveries' => @deliveries, 'Events' => @events, 'Incidents' => @incidents }

    # Include archived PIs for payment history, not for current operational counts.
    financial_pi_ids = CarImportRecord.pis.to_a.select do |record|
      CarImportRecord.identity(record.fields['Project No.']) == CarImportRecord.identity(@project_number)
    end.map(&:id)
    @payment_orders = visible_payment_orders.where(car_pi_id: financial_pi_ids)
      .includes(:car_pi, :user, :bank).order(created_at: :desc).to_a
    @swifts = @car_project.project_swifts.includes(:bank, documents_attachments: :blob)
      .order(created_at: :desc).to_a

    @tab = COLUMNS.key?(params[:tab]) ? params[:tab] : 'PIs'
    @columns = COLUMNS.fetch(@tab)
    @query = params[:search].to_s.strip
    @status = params[:status].to_s.presence
    rows = @datasets.fetch(@tab)
    rows = filter_fleet_stage(rows, project: @project_number)
    rows = filter_and_sort_statuses(rows)
    rows = rows.select { |r| r.fields.values.join(' ').downcase.include?(@query.downcase) } if @query.present?
    @records = Kaminari.paginate_array(rows).page(params[:page]).per(25)
  end

  # Export the whole current snapshot (or just the requested project), never
  # merely the currently paginated rows. Existing car-access rules apply.
  def export_vins
    project_record = CarImportRecord.car_projects.find(params[:project_id].to_s) if params[:project_id].present?
    snapshot = CarImportRecord.snapshot
    export = CarVinExport.new(snapshot: snapshot, project: project_record&.external_key)
    suffix = project_record ? "-project-#{project_record.id}" : ""
    response.headers["Cache-Control"] = "private, no-store"
    send_data export.xlsx,
              filename: "vehicle-vins#{suffix}-#{Date.current.iso8601}.xlsx",
              type: CarVinExport::CONTENT_TYPE, disposition: "attachment"
  end

  def import
    files = params[:files]
    raise CarImportRecord::ImportError, 'Select all six CSV files' unless files.is_a?(ActionController::Parameters)
    counts = CarImportRecord.import!(files, user: current_user)
    redirect_to cars_path(view: "classic"), notice: "Snapshot updated: #{counts.map { |name, count| "#{name}: #{count}" }.join(' · ')}", status: :see_other
  rescue CarImportRecord::ImportError => e
    redirect_to cars_path(view: "classic"), alert: e.message, status: :see_other
  rescue ActiveRecord::ActiveRecordError => e
    Rails.logger.error("Cars import failed: #{e.class}")
    redirect_to cars_path(view: 'classic'), alert: 'Import failed. Existing data was not changed.', status: :see_other
  end

  private

  # The traditional Cars register and project pages are now the defaults.
  # Only an explicit Fleet Dashboard link opens the map. All old filtered,
  # paginated and view=classic links retain their register behavior.
  def fleet_view?
    params[:view] == "fleet" && %i[tab project pi search status page fleet_stage].none? { |key| params[key].present? }
  end

  # Map detail links and register rows must use the exact same VIN selection.
  # Only the existing authorized Cars register accepts this optional filter.
  def filter_fleet_stage(rows, project:)
    return rows unless @tab == 'Cars'

    @fleet_stage = FleetBrief::STAGES.keys.find { |stage| stage.to_s == params[:fleet_stage].to_s }
    return rows unless @fleet_stage

    @fleet_supplier = params[:fleet_supplier].to_s.presence if @fleet_stage == :warehouse
    fleet = FleetBrief.new(snapshot: @snapshot, project: project, imported_at: CarImportRecord.last_import_at(@snapshot))
    vins = fleet.vehicle_keys(@fleet_stage, supplier: @fleet_supplier).to_set
    rows.select { |record| vins.include?(CarImportRecord.identity(record.external_key)) }
  end

  def filter_and_sort_statuses(rows)
    return rows unless CarImportRecord::HEADERS.fetch(@tab).include?('Status')

    @statuses = rows.map { |r| CarImportRecord.status_value(r.fields['Status']) }
                    .uniq.sort_by { |status| CarImportRecord.status_sort_key(status) }
    rows = rows.select { |r| CarImportRecord.status_value(r.fields['Status']) == @status } if @status
    rows.sort_by { |r| [CarImportRecord.status_sort_key(r.fields['Status']), r.external_key.to_s] }
  end

  def visible_payment_orders
    cu = current_user
    base = PaymentOrder.car_payment_visible_scope(cu)
    return base if cu.admin? || cu.ceo? || cu.cob? || cu.accounting? || (cu.is_manager && cu.procurement?)

    role_ids = if cu.logistics?
      PaymentOrder.joins(:user).where(users: {role: %w[sales procurement logistics]}).where.not(user_id: 9).select(:id)
    else
      PaymentOrder.filtered_by_role(cu).where.not(user_id: 9).select(:id)
    end
    result = base.where(id: role_ids).or(base.where(user_id: cu.id))
    result = result.or(base.where.not(car_pi_id: nil)) if cu.id == 15
    result
  end

  def require_car_access
    head :forbidden unless current_user.car_access?
  end

  def require_import_access
    head :forbidden unless current_user.id == 31
  end
end
