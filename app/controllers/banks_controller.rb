class BanksController < ApplicationController
  before_action :authenticate_user!
  before_action :set_bank, only: %i[show edit update destroy transactions]
  before_action :set_access_to_secret, only: %i[show]

  PAGE_SIZES = [10, 25, 50, 100].freeze
  LEDGER_TYPES = { "PaymentOrder" => "Payment order", "Swift" => "SWIFT",
                   "Transfer" => "Transfer", "Deposit" => "Deposit" }.freeze
  SECTION_KEYS = %w[transfers deposits swifts waiting paid].freeze

  def index
    @bank_count = Bank.count
    @exchange_count = Bank.where(kind: true).count
    @account_count = @bank_count - @exchange_count
    @currencies = Bank.distinct.pluck(:currency).compact.reject(&:blank?).sort
    scope = Bank.all
    query = filter_value(:q)
    if query.present?
      match = scope.where("LOWER(banks.name) LIKE ? ESCAPE '!'", like_pattern(query))
      match = match.or(scope.where(id: numeric_reference(query))) if numeric_reference(query)
      scope = match
    end
    case filter_value(:kind)
    when "account" then scope = scope.where(kind: [false, nil])
    when "exchange" then scope = scope.where(kind: true)
    end
    currency = filter_value(:currency)
    scope = scope.where(currency: currency) if @currencies.include?(currency)
    sort = { "name" => { name: :asc, id: :asc },
             "updated" => { updated_at: :desc, id: :desc },
             "oldest" => { created_at: :asc, id: :asc } }.fetch(filter_value(:sort), { created_at: :desc, id: :desc })
    @banks = paginate_scope(scope.order(sort), :page, :per, 25)
  end

  def show
    @deposits = @bank.deposits.with_attached_document.order(created_at: :desc)
    @all_transfers = @bank.withdrawn_transfers
                          .or(@bank.deposited_transfers)
                          .includes(:withdraw_from_bank, :deposited_to_bank).with_attached_document
                          .order(created_at: :desc)

    # Include legacy project SWIFTs and car-project SWIFTs, respecting the
    # visibility rule used by the SWIFT module itself.
    swift_scope = Swift.visible_to(current_user).where(bank_id: @bank.id)
    @swifts = swift_scope.with_bank_and_ci.includes(ci: :project).with_attached_documents
                         .order(created_at: :desc)

    pending_swifts = swift_scope.where(
      confirmed: [nil, false],
      rejected: [nil, false]
    )

    @sum_unconfirmed_unrejected_swifts = 0
    pending_amounts = pending_swifts.pluck(:currency, :amount)
    pending_amounts.each do |currency, amount|
      converted_amount =
        if currency == @bank.currency
          amount
        elsif currency == "dollar"
          amount * 3.67
        else
          amount / 3.67
        end

      @sum_unconfirmed_unrejected_swifts += converted_amount.to_i
    end

    # Keep the existing bank-page behavior: show the PO reference, but mask
    # confidential details in the view unless the user owns the order or has
    # secret-order access.
    @waiting_payment_orders = @bank.payment_orders
      .includes(:user)
      .where(status: "wait for payment")
      .order(created_at: :desc)

    @paid_payment_orders = @bank.payment_orders
      .where(id: ActiveStorage::Attachment.where(record_type: "PaymentOrder", name: "receipt").select(:record_id))
      .includes(:user).with_attached_receipt
      .order(created_at: :desc)

    # Capture account-wide metrics before applying section filters or pagination.
    @pending_swift_count = pending_amounts.size
    @waiting_payment_count = @waiting_payment_orders.count
    @section_query = request.query_parameters.slice(*SECTION_KEYS.flat_map { |key| %w[q status project per page].map { |field| "#{key}_#{field}" } })
                            .select { |_, value| value.is_a?(String) }
    @section_totals = {}

    @all_transfers = section_page(filter_transfers(@all_transfers), :transfers)
    @deposits = section_page(search_deposits(@deposits), :deposits)
    @swifts = section_page(filter_swifts(@swifts), :swifts)
    @waiting_payment_orders = section_page(search_payment_orders(@waiting_payment_orders, :waiting), :waiting)
    @paid_payment_orders = section_page(search_payment_orders(@paid_payment_orders, :paid), :paid)
  end

  def new
    @bank = Bank.new
  end

  def create
    @bank = Bank.new(bank_params)
    if @bank.save
      redirect_to @bank, notice: "Bank was successfully created."
    else
      render :new
    end
  end

  def edit
  end

  def update
    if @bank.update(bank_params)
      redirect_to @bank, notice: "Bank was successfully updated."
    else
      render :edit
    end
  end

  def export
    csv_data = Transaction.to_csv
    send_data csv_data,
              filename: "transactions-#{Date.today}.csv",
              type: "text/csv"
  end

  def destroy
    @bank.destroy
    redirect_to banks_url, notice: "Bank was successfully destroyed."
  end

  def transactions
    prepare_ledger(@bank.transactions)
  end

  def transaction
    prepare_ledger(Transaction.all)
  end

  private

  def filter_value(key)
    value = params[key]
    value.is_a?(String) ? value.strip[0, 150] : ""
  end

  def like_pattern(value)
    "%#{ActiveRecord::Base.sanitize_sql_like(value.downcase, '!')}%"
  end

  def numeric_reference(value)
    # IDs are exact matches, not partial matches. Accept e.g. #123 or PO #123.
    match = value.match(/\A(?:PO|P\.O\.?|SWIFT|TRANSFER|DEPOSIT|TX)?\s*#?\s*(\d{1,18})\z/i)
    match && match[1].to_i
  end

  def paginate_scope(scope, page_key, per_key, default)
    per = filter_value(per_key).to_i
    per = default unless PAGE_SIZES.include?(per)
    page = filter_value(page_key).to_i.clamp(1, 1_000_000)
    result = scope.page(page).per(per)
    # A stale bookmark or removed record should not leave a blank last page.
    if page > 1 && page > result.total_pages
      result = scope.page([result.total_pages, 1].max).per(per)
    end
    result
  end

  def section_page(scope, key)
    scope = scope.order(id: :desc)
    result = paginate_scope(scope, "#{key}_page", "#{key}_per", 10)
    @section_totals[key] = result.total_count
    result
  end

  def filter_transfers(scope)
    case filter_value(:transfers_status)
    when "pending" then scope = scope.where(confirmed: [nil, false], rejected: [nil, false])
    when "confirmed" then scope = scope.where(confirmed: true, rejected: [nil, false])
    when "rejected" then scope = scope.where(rejected: true)
    end
    query = filter_value(:transfers_q)
    return scope if query.blank?
    bank_ids = Bank.where("LOWER(banks.name) LIKE ? ESCAPE '!'", like_pattern(query)).select(:id)
    match = scope.where(withdraw_from: bank_ids).or(scope.where(deposited_to: bank_ids))
    match = match.or(scope.where(id: numeric_reference(query))) if numeric_reference(query)
    match
  end

  def search_deposits(scope)
    query = filter_value(:deposits_q)
    return scope if query.blank?
    match = scope.where("LOWER(deposits.details) LIKE ? ESCAPE '!'", like_pattern(query))
    match = match.or(scope.where(id: numeric_reference(query))) if numeric_reference(query)
    match
  end

  def swift_search(scope, query)
    pattern = like_pattern(query)
    sender = Swift.connection.quote_column_name("from")
    car_ids = CarImportRecord.car_projects.where("LOWER(car_import_records.external_key) LIKE ? ESCAPE '!'", pattern).select(:id)
    legacy_ids = Project.where("LOWER(projects.number) LIKE ? ESCAPE '!'", pattern).select(:id)
    ci_ids = Ci.where(project_id: legacy_ids).select(:id)
    match = scope.where("LOWER(swifts.project_number) LIKE ? ESCAPE '!' OR LOWER(swifts.#{sender}) LIKE ? ESCAPE '!'", pattern, pattern)
    match = match.or(scope.where(car_project_id: car_ids)).or(scope.where(project_id: legacy_ids)).or(scope.where(ci_id: ci_ids))
    match = match.or(scope.where(id: numeric_reference(query))) if numeric_reference(query)
    match
  end

  def filter_swifts(scope)
    case filter_value(:swifts_status)
    when "pending" then scope = scope.where(confirmed: [nil, false], rejected: [nil, false])
    when "confirmed" then scope = scope.where(confirmed: true, rejected: [nil, false])
    when "rejected" then scope = scope.where(rejected: true)
    end
    case filter_value(:swifts_project)
    when "cars" then scope = scope.where.not(car_project_id: nil)
    when "legacy"
      legacy = scope.where(car_project_id: nil)
      scope = legacy.where.not(project_id: nil).or(legacy.where.not(ci_id: nil))
    when "none" then scope = scope.where(car_project_id: nil, project_id: nil, ci_id: nil)
    end
    query = filter_value(:swifts_q)
    query.present? ? swift_search(scope, query) : scope
  end

  def search_payment_orders(scope, key)
    query = filter_value("#{key}_q")
    return scope if query.blank?
    # Do not let search results reveal masked Mahramane details or requester names.
    allowed = PaymentOrder.all
    unless @access_to_secret
      allowed = allowed.where(mahramane: [false, nil]).or(allowed.where(user_id: current_user.id))
    end
    pattern = like_pattern(query)
    # User#name is a Ruby method combining first_name and last_name, not a column.
    users = User.all
    query.split.first(12).each do |word|
      term = like_pattern(word)
      users = users.where("LOWER(users.first_name) LIKE ? ESCAPE '!' OR LOWER(users.last_name) LIKE ? ESCAPE '!'", term, term)
    end
    users = users.select(:id)
    matching = allowed.where("LOWER(payment_orders.details) LIKE ? ESCAPE '!'", pattern)
                      .or(allowed.where(user_id: users)).select(:id)
    result = scope.where(id: matching)
    result = result.or(scope.where(id: numeric_reference(query))) if numeric_reference(query)
    result
  end

  def ledger_date(key)
    value = filter_value(key)
    return nil if value.blank?
    date = Date.iso8601(value)
    raise ArgumentError unless value.match?(/\A\d{4}-\d{2}-\d{2}\z/) && date.year.between?(1900, 9998)
    date
  rescue ArgumentError
    @filter_errors << "Invalid #{key == :start_date ? 'start' : 'end'} date."
    nil
  end

  def prepare_ledger(scope)
    @filter_errors = []
    @ledger_types = LEDGER_TYPES
    @bank_options = Bank.order(:name, :id).pluck(:name, :id) unless @bank
    @currencies = Bank.distinct.pluck(:currency).compact.reject(&:blank?).sort unless @bank
    unless @bank
      bank_id = numeric_reference(filter_value(:bank_id))
      scope = scope.where(bank_id: bank_id) if bank_id
      currency = filter_value(:currency)
      scope = scope.where(bank_id: Bank.where(currency: currency).select(:id)) if @currencies.include?(currency)
    end
    type = filter_value(:type)
    scope = scope.where(transactionable_type: type) if LEDGER_TYPES.key?(type)
    case filter_value(:direction)
    when "deposit" then scope = scope.where("transactions.deposit_amount > 0")
    when "withdrawal" then scope = scope.where("transactions.withdrawal_amount > 0")
    end
    from = ledger_date(:start_date)
    to = ledger_date(:end_date)
    @filter_errors << "Start date must not be after end date." if from && to && from > to
    # The existing ledger displays UTC + 03:30. Filter using that same clock.
    if @filter_errors.any?
      scope = scope.none
    else
      scope = scope.where("transactions.created_at >= ?", Time.utc(from.year, from.month, from.day) - 3.5.hours) if from
      if to
        tomorrow = to + 1
        scope = scope.where("transactions.created_at < ?", Time.utc(tomorrow.year, tomorrow.month, tomorrow.day) - 3.5.hours)
      end
    end
    query = filter_value(:q)
    if query.present?
      bank_ids = Bank.where("LOWER(banks.name) LIKE ? ESCAPE '!'", like_pattern(query)).select(:id)
      matching = scope.where(bank_id: bank_ids)
      matching_types = LEDGER_TYPES.select { |key, label| key.downcase.include?(query.downcase) || label.downcase.include?(query.downcase) }.keys
      matching = matching.or(scope.where(transactionable_type: matching_types)) if matching_types.any?
      if (id = numeric_reference(query))
        matching = matching.or(scope.where(id: id)).or(scope.where(transactionable_id: id))
      end
      swift_ids = swift_search(Swift.visible_to(current_user), query).select(:id)
      matching = matching.or(scope.where(transactionable_type: "Swift", transactionable_id: swift_ids))
      scope = matching
    end
    order = filter_value(:sort) == "oldest" ? :asc : :desc
    @transactions = paginate_scope(scope.includes(:bank).order(created_at: order, id: order), :page, :per, 25)
    # Only load visible SWIFT project information for the rows on this page.
    ids = @transactions.select { |t| t.transactionable_type == "Swift" }.map(&:transactionable_id)
    @ledger_swifts = Swift.visible_to(current_user).where(id: ids).includes(:car_project, :project, ci: :project).index_by(&:id)
  end

  def set_access_to_secret
    @access_to_secret =
      current_user.ceo? ||
      current_user.cob? ||
      current_user.admin? ||
      (current_user.accounting? && current_user.is_manager) ||
      (current_user.procurement? && current_user.is_manager)
  end

  def set_bank
    @bank = Bank.find(params[:id])
  end

  def bank_params
    params.require(:bank).permit(:name, :kind, :currency, :account_balance, :checked_balance)
  end
end
