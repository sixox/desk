class PaymentOrdersController < ApplicationController
	before_action :authenticate_user!
	before_action :set_payment_order, only: %i[ show edit reject confirm update destroy hamed_confirm toggle_announce]
  before_action :set_form_items, only: %i[new edit create update]
  before_action :check_car_pi_submission, only: %i[create update]
	before_action :set_access_to_secret, only: %i[ show index not_paid not_confirmed finished rejected pending not_delivered mine confirmable reports]
	



	def export
		if params[:start_date].present? && params[:end_date].present?
			start_date = Date.parse(params[:start_date])
			end_date = Date.parse(params[:end_date]).end_of_day
			payment_orders = PaymentOrder.car_payment_visible_scope(current_user).where(created_at: start_date..end_date)

			if payment_orders.exists?
				csv_data = payment_orders.to_csv

				send_data csv_data,
				filename: "payment_orders-#{start_date}-to-#{end_date}.csv",
				type: 'text/csv'
			else
				redirect_to payment_orders_path, alert: "No payment orders found for the selected date range."
			end
		else
			redirect_to payment_orders_path, alert: "Please provide both start and end dates."
		end
	end

	def show
	end

	def index
		@in_page = "index"
		cu = current_user

	  # Initialize Ransack search object with parameters from the view
	  @q = PaymentOrder.ransack(params[:q])

	  if cu.ceo? || cu.admin? || cu.accounting? || cu.vc? || cu.cob?
	  	@payment_orders = apply_directory_search(@q.result).order(created_at: :desc).page(params[:page]).per(6)
	  	
elsif cu.logistics?
  scope = apply_directory_search(@q.result)
  @payment_orders = department_payment_order_scope(
    scope,
    cu,
    roles: %w[sales procurement logistics]
  ).order(created_at: :desc).page(params[:page]).per(6)

else
  scope = apply_directory_search(@q.result)
  @payment_orders = department_payment_order_scope(
    scope,
    cu
  ).order(created_at: :desc).page(params[:page]).per(6)
end

	end



	def new	
		@payment_order = current_user.payment_orders.new
if current_user.car_access? && params[:car_pi_id].present?
  @payment_order.car_pi = CarImportRecord.pis.current.find(params[:car_pi_id])
end
	end


	def edit
    return head :forbidden unless @payment_order.modifiable_by?(current_user) || (current_user.admin? && @payment_order.car_payment_visible_to?(current_user))
	end

  def reject
    @payment_order.with_lock do
      step = @payment_order.approval_step_for(current_user)
      return head :forbidden unless step
      @payment_order.update!(
        reject_by: @payment_order.rejection_code_for(step),
        rejected_at: Time.current
      )
    end
    redirect_to payment_orders_path, notice: "Payment order rejected successfully", status: :see_other
  rescue ActiveRecord::RecordInvalid
    render :show, status: :unprocessable_entity
  end

def hamed_confirm
  @payment_order.with_lock do
    unless @payment_order.hamed_confirmable_by?(current_user)
      return head :forbidden
    end
    @payment_order.update!(hamed_confirm: true, hamed_confirmed_at: Time.current)
  end
  redirect_to confirmable_payment_orders_path, notice: 'Hamed confirmation saved.', status: :see_other
end
  def confirm
    @payment_order.with_lock do
      step = @payment_order.approval_step_for(current_user)
      return head :forbidden unless step
      @payment_order.confirm_stage!(step, current_user)
    end
    redirect_to payment_orders_path, notice: "Payment order confirmed successfully", status: :see_other
  rescue ActiveRecord::RecordInvalid
    render :show, status: :unprocessable_entity
  end

  def delivered
    @payment_order = PaymentOrder.find(params[:id])
    @payment_order.with_lock do
      return head :forbidden unless @payment_order.deliverable_by?(current_user)
      @payment_order.skip_coo_confirmation_requirement = true
      @payment_order.update!(delivery_confirm: true, delivered_at: Time.current)
    end
    redirect_to payment_orders_path, notice: "Payment order was successfully updated", status: :see_other
  end

	def not_paid
		@in_page = "notp"
		cu = current_user

	  # Initialize Ransack search object
	  @q = PaymentOrder.ransack(params[:q])
	  
	  if cu.ceo? || cu.admin? || cu.accounting? || cu.vc? ||cu.cob?
	  	@payment_orders = apply_directory_search(@q.result)
	  	.where(status: 'wait for payment')
	  	.order(created_at: :desc)
	  	.page(params[:page])
	  	.per(6)
	  else
	  	base_query = apply_directory_search(@q.result).where(status: 'wait for payment')
@payment_orders = department_payment_order_scope(base_query, cu)
  .order(created_at: :desc).page(params[:page]).per(6)
	  end
	  render 'index'
	end

	def not_confirmed
		@in_page = "not confirmed"
		cu = current_user

	  # Initialize Ransack search object
	  @q = PaymentOrder.ransack(params[:q])

	  base_query = apply_directory_search(@q.result).where(status: 'wait for confirm', reject_by: nil).order(created_at: :desc)

	  if cu.ceo? || cu.admin? || cu.accounting? || cu.vc? || cu.cob?
	  	@payment_orders = base_query.page(params[:page]).per(6)
	  else
	  	@payment_orders = department_payment_order_scope(base_query, cu)
  .page(params[:page]).per(6)
	  end
	  render 'index'
	end

	def finished
		@in_page = "finished"
		cu = current_user

	  # Initialize Ransack search object
	  @q = PaymentOrder.ransack(params[:q])

	  if cu.ceo? || cu.admin? || cu.accounting? || cu.cob? || cu.vc?
	  	@payment_orders = apply_directory_search(@q.result)
	  	.where(status: 'delivered')
	  	.order(created_at: :desc)
	  	.page(params[:page])
	  	.per(6)
	  else
	  	base_query = apply_directory_search(@q.result).where(status: 'delivered')
@payment_orders = department_payment_order_scope(base_query, cu)
  .order(created_at: :desc).page(params[:page]).per(6)
	  end
	  render 'index'
	end

	def rejected
		@in_page = "rejected"
		cu = current_user

	  # Initialize Ransack search object
	  @q = PaymentOrder.ransack(params[:q])

	  if cu.ceo? || cu.admin? || cu.cob? || cu.accounting? || cu.vc?
	  	@payment_orders = apply_directory_search(@q.result)
	  	.where(status: 'rejected')
	  	.order(created_at: :desc)
	  	.page(params[:page])
	  	.per(6)
	  else
	  	base_query = apply_directory_search(@q.result).where(status: 'rejected')
@payment_orders = department_payment_order_scope(base_query, cu)
  .order(created_at: :desc).page(params[:page]).per(6)
	  end
	  render 'index'
	end

	def pending
		@in_page = "pending"
		cu = current_user

	  # Initialize Ransack search object
	  @q = PaymentOrder.ransack(params[:q])

	  if cu.ceo? || cu.admin? || cu.cob? || cu.accounting? || cu.vc?
	  	@payment_orders = apply_directory_search(@q.result)
	  	.where.not(status: 'delivered')
	  	.order(created_at: :desc)
	  	.page(params[:page])
	  	.per(6)
	  else
	  	base_query = apply_directory_search(@q.result).where.not(status: 'delivered')
@payment_orders = department_payment_order_scope(base_query, cu)
  .order(created_at: :desc).page(params[:page]).per(6)
	  end
	  render 'index'
	end

	def not_delivered
		@in_page = "notd"
		cu = current_user

	  # Initialize Ransack search object
	  @q = PaymentOrder.ransack(params[:q])

	  if cu.ceo? || cu.admin? || cu.cob? || cu.accounting? || cu.vc?
	  	@payment_orders = apply_directory_search(@q.result)
	  	.where(status: 'wait for delivery')
	  	.order(created_at: :desc)
	  	.page(params[:page])
	  	.per(6)
	  else
	  	base_query = apply_directory_search(@q.result).where(status: 'wait for delivery')
@payment_orders = department_payment_order_scope(base_query, cu)
  .order(created_at: :desc).page(params[:page]).per(6)
	  end
	  render 'index'
	end

	def mine
		@in_page = "mine"
		cu = current_user
		status = params[:status]

	  # Initialize Ransack search object
	  @q = cu.payment_orders.ransack(params[:q])

	  if status.present?
	  	@payment_orders = apply_directory_search(@q.result)
	  	.by_status(status)
	  	.order(created_at: :desc)
	  	.page(params[:page])
	  	.per(6)
	  else
	  	@payment_orders = apply_directory_search(@q.result)
	  	.order(created_at: :desc)
	  	.page(params[:page])
	  	.per(6)
	  end
	  render 'index'
	end

def confirmable
  @in_page = 'confirmable'
  cu = current_user
  @q = PaymentOrder.ransack(params[:q])
  base = apply_directory_search(@q.result)
  ids = PaymentOrder.where(id: PaymentOrder.confirmation_queue_for(cu).select(:id))
  if cu.id == 15
    ids = ids.or(PaymentOrder.where(id: PaymentOrder.hamed_queue_for(cu).select(:id)))
  end
  @payment_orders = base.where(id: ids.select(:id))
    .where(id: PaymentOrder.car_payment_visible_scope(cu).select(:id))
    .includes(:user, :car_pi).order(created_at: :desc).page(params[:page]).per(6)
  if cu.accounting?
    @release_requests = ReleaseRequest.where(confirmed: [false, nil]).includes(booking: { project: { pi: :customer } }).order(created_at: :desc)
  end
  if cu.vc?
    @transfers = Transfer.where(confirmed: [nil, false], rejected: [nil, false], coo_confirmed: true)
  elsif cu.ceo?
    @transfers = Transfer.where(confirmed: [nil, false], rejected: [nil, false], coo_confirmed: [nil, false])
  end
  @pis = Pi.where(confirmed: [nil, false], rejected: [nil, false]) if cu.vc?
  render 'index'
end
	def reports
		if ActiveRecord::Base.connection.adapter_name.downcase == 'sqlite'
			@distinct_years = PaymentOrder.distinct.pluck(Arel.sql("strftime('%Y', created_at)")).map(&:to_i)
			@distinct_months = PaymentOrder.distinct.pluck(Arel.sql("strftime('%m', created_at)")).map(&:to_i)
		else
			@distinct_years = PaymentOrder.distinct.pluck(Arel.sql("DATE_FORMAT(created_at, '%Y')")).map(&:to_i)
			@distinct_months = PaymentOrder.distinct.pluck(Arel.sql("DATE_FORMAT(created_at, '%m')")).map(&:to_i)
		end


		selected_date = parse_selected_date(params.dig(:selected_date, :year), params.dig(:selected_date, :month))
		@selected_year = selected_date&.year || Date.current.year
		@selected_month = selected_date&.month || Date.current.month

		@not_paid_dollar = PaymentOrder.filtered_orders('wait for payment', 'dollar', selected_date).joins(:user)
		.select('payment_orders.*, users.role as user_role')
		@not_paid_rial = PaymentOrder.filtered_orders('wait for payment', 'rial', selected_date).joins(:user)
		.select('payment_orders.*, users.role as user_role')
		@not_paid_dirham = PaymentOrder.filtered_orders('wait for payment', 'dirham', selected_date).joins(:user)
		.select('payment_orders.*, users.role as user_role')
		@paid_dollar = PaymentOrder.paid_by_currency(selected_date, 'dollar').joins(:user)
		.select('payment_orders.*, users.role as user_role')
		@paid_rial = PaymentOrder.paid_by_currency(selected_date, 'rial').joins(:user)
		.select('payment_orders.*, users.role as user_role')
		@paid_dirham = PaymentOrder.paid_by_currency(selected_date, 'dirham').joins(:user)
		.select('payment_orders.*, users.role as user_role')
		@sum_not_paid_dollar = @not_paid_dollar.sum(:amount)
		@sum_not_paid_rial = @not_paid_rial.sum(:amount)
		@sum_not_paid_dirham = @not_paid_dirham.sum(:amount)
		@sum_paid_dollar = @paid_dollar.sum(:amount)
		@sum_paid_rial = @paid_rial.sum(:amount)
		@sum_paid_dirham = @paid_dirham.sum(:amount)

	end





	def create


		@payment_order = current_user.payment_orders.new(payment_order_params)
		@payment_order.user = current_user
		# respond_to do |format|
		# 	if @payment_order.save
		# 		if !current_user.is_manager
		# 			users_to_notify = User.where(role: current_user.role, is_manager: true)
		# 			users_to_notify.each do |user|
		# 				user.notifications.create(
		# 					payment_id: params[:id],
		# 					message: 'Confirmation required for Payment order',
		# 					is_read: false,
		# 					link_to_action: payment_order_path(@payment_order)
		# 					)
		# 			end

		# 		end
		# 		format.turbo_stream { render turbo_stream: turbo_stream.prepend('payment_order_items', partial: 'payment_orders/payment_order', locals: { payment_order: @payment_order }) }
		# 	else
		# 		format.turbo_stream { render turbo_stream: turbo_stream.replace('remote_modal', partial: 'shared/turbo_modal', locals: { form_partial: 'payment_orders/form', modal_title: 'Add payment_order' })}
		# 	end
		# end
		respond_to do |format|
			if @payment_order.save
				
				format.turbo_stream do
					render turbo_stream: [
						turbo_stream.prepend('payment_order_items', partial: 'payment_orders/payment_order', locals: { payment_order: @payment_order }),
						turbo_stream.update('notices', partial: 'shared/notices', locals: { notice: 'Payment order was successfully created.' })
					]
				end
			else
				format.turbo_stream do 
					render turbo_stream: turbo_stream.replace('remote_modal', partial: 'shared/turbo_modal', locals: { form_partial: 'payment_orders/form', modal_title: 'Add payment_order' })
				end
			end
		end

	end

  def update
    @payment_order.with_lock do
      actor = current_user
      attrs = payment_order_params
      can_edit = @payment_order.modifiable_by?(actor) ||
        (actor.admin? && @payment_order.car_payment_visible_to?(actor))
      can_account = @payment_order.accounting_manageable_by?(actor)

      if attrs[:receipt].present?
        return head :forbidden unless can_account && @payment_order.status == "wait for payment"
        # Only the accounting fields may be changed while recording a payment.
        return head :unprocessable_entity if @payment_order.receipt.attached?
        @payment_order.assign_attributes(attrs.slice(:exchange_rate, :exchange_amount, :bank_id, :inserted, :receipt))
        bank = @payment_order.bank
        unless bank
          @payment_order.errors.add(:bank, "must be selected")
          return render :show, status: :unprocessable_entity
        end
        bank.with_lock do
          if @payment_order.currency != bank.currency && @payment_order.exchange_amount.blank?
            @payment_order.errors.add(:currency, "does not match with the bank's currency and no exchange amount provided")
            return render :show, status: :unprocessable_entity
          end
          amount = @payment_order.exchange_amount.presence || @payment_order.amount
          balance_before = bank.account_balance
          bank.update!(account_balance: balance_before - amount)
          @payment_order.save!
          @payment_order.transactions.create!(
            withdrawal_amount: amount.to_i,
            bank: bank,
            balance_before_transaction: balance_before.to_i,
            balance_after_transaction: bank.account_balance.to_i
          )
        end
      elsif can_account && (attrs.keys.map(&:to_s) - %w[exchange_rate exchange_amount bank_id inserted receipt]).empty?
        @payment_order.update!(attrs.except(:receipt))
      elsif can_edit
        @payment_order.update!(attrs.except(:receipt))
      else
        return head :forbidden
      end
    end
    redirect_to @payment_order, notice: "Payment order was successfully updated.", status: :see_other
  rescue ActiveRecord::RecordInvalid => error
    @payment_order.errors.add(:base, error.record.errors.full_messages.to_sentence) unless error.record == @payment_order
    respond_to do |format|
      format.html { render :show, status: :unprocessable_entity }
      format.turbo_stream { render turbo_stream: turbo_stream.replace('remote_modal', partial: 'shared/turbo_modal', locals: { form_partial: 'payment_orders/form', modal_title: 'Edit payment_order' }), status: :unprocessable_entity }
    end
  end

	def toggle_announce
    return head :forbidden unless @payment_order.accounting_manageable_by?(current_user) && @payment_order.status == 'wait for payment'
		@payment_order.update(announce: !@payment_order.announce)
		
		respond_to do |format|
			format.html { redirect_back fallback_location: @payment_order, notice: "Announce status updated." }
		    format.turbo_stream # For Turbo updates (if using Turbo)
		end
	end

  def destroy
    @payment_order.with_lock do
      return head :forbidden unless @payment_order.modifiable_by?(current_user)
      @payment_order.destroy!
    end
    respond_to do |format|
      format.html { redirect_to payment_orders_path, notice: "Payment order deleted", status: :see_other }
      format.turbo_stream { render turbo_stream: turbo_stream.remove("payment_order_item_#{@payment_order.id}") }
    end
  end




private

def department_payment_order_scope(scope, user, roles: [user.role])
  department_user_ids = User.where(role: roles).where.not(role: 'ceo').select(:id)
  department_scope = scope.where(user_id: department_user_ids)

  return department_scope unless user.id == 15

  hamed_car_scope = scope
    .where.not(car_pi_id: nil)
    .where(id: PaymentOrder.car_payment_visible_scope(user).select(:id))

  department_scope.or(hamed_car_scope)
end

def apply_directory_search(relation)

		term = params[:search].to_s.strip
		return relation if term.blank?

		search_term = "%#{ActiveRecord::Base.sanitize_sql_like(term)}%"

		relation
		.left_joins(:project, :ballance)
		.where(
			<<~SQL,
			CAST(payment_orders.id AS CHAR) LIKE :term
			OR payment_orders.details LIKE :term
			OR CAST(payment_orders.amount AS CHAR) LIKE :term
			OR projects.number LIKE :term
			OR ballances.number LIKE :term
			SQL
			term: search_term
			)
	end

	def parse_selected_date(selected_year_param, selected_month_param)
		if selected_year_param.present? && selected_month_param.present?
			selected_year = selected_year_param.to_i
			selected_month = selected_month_param.to_i
			Date.new(selected_year, selected_month)
		else
	    nil # Handle the case when no year and month are selected
	end
end


def set_payment_order
	@payment_order = PaymentOrder.find(params[:id])	
	@banks = Bank.all

end

def check_car_pi_submission
  submitted = params[:payment_order]
  return unless submitted.respond_to?(:key?) && submitted.key?(:car_pi_id)
  return head :forbidden unless current_user.car_access?
  value = submitted[:car_pi_id].presence
  return if @payment_order && value.to_s == @payment_order.car_pi_id.to_s
  if @payment_order
    permitted = @payment_order.user_id == current_user.id || current_user.admin? || current_user.ceo?
    return head :forbidden unless permitted && @payment_order.car_payment_visible_to?(current_user)
    return head :unprocessable_entity if @payment_order.car_pi_locked? || @payment_order.receipt.attached? || submitted.key?(:receipt)
  end
  return head :unprocessable_entity if value && !CarImportRecord.pis.current.exists?(id: value)
end

def set_form_items
	@ballances = Ballance.all.reverse
	@projects = Project.all.reverse
	@bookings = Booking.all.reverse
	@spis = Spi.all.reverse
	@scis = Sci.all.reverse
	@banks = Bank.all


end

def set_access_to_secret
	if current_user.vc? || current_user.cob? || current_user.admin? || (current_user.accounting? && current_user.is_manager ) || current_user.ceo?
		@access_to_secret = true
	end
end


def payment_order_params
	params.require(:payment_order).permit(
		:reference,
		:amount,
		:from,
		:to,
		:receiver,
		:receiver_account,
		:details,
		:exchange_rate,
		:exchange_amount,
		:have_factor,
		:inserted,
		:payment_type,

		:currency,

		:project_id,
		:sci_id,
		:spi_id,
		:ballance_id,
		:booking_id,
		:is_rahkarsazan,
		:document,

		*(action_name == 'update' ? [:receipt] : []),

		:bank_id,
		:mahramane,
    :cost_type,
    *(current_user.car_access? ? [:car_pi_id] : [])
		)
end


end