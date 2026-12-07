class BanksController < ApplicationController
  before_action :authenticate_user!
  before_action :set_bank, only: %i[show edit update destroy transactions]
  before_action :set_access_to_secret, only: %i[show]

  def index
    @banks = Bank.order(created_at: :desc)
  end

  def show
    @deposits = @bank.deposits.order(created_at: :desc)
    @all_transfers = @bank.withdrawn_transfers
                          .or(@bank.deposited_transfers)
                          .includes(:withdraw_from_bank, :deposited_to_bank)
                          .order(created_at: :desc)

    # Include legacy project SWIFTs and car-project SWIFTs, respecting the
    # visibility rule used by the SWIFT module itself.
    @swifts = Swift.visible_to(current_user)
                   .with_bank_and_ci
                   .where(bank_id: @bank.id)
                   .order(created_at: :desc)

    @confirmed_swifts = @swifts.where(confirmed: true)
    @unconfirmed_unrejected_swifts = @swifts.where(
      confirmed: [nil, false],
      rejected: [nil, false]
    )

    @sum_unconfirmed_unrejected_swifts = 0
    @unconfirmed_unrejected_swifts.each do |swift|
      converted_amount =
        if swift.currency == @bank.currency
          swift.amount
        elsif swift.currency == "dollar"
          swift.amount * 3.67
        else
          swift.amount / 3.67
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
      .includes(:user)
      .joins(:receipt_attachment)
      .order(created_at: :desc)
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
    transactions = @bank.transactions.includes(:transactionable)
    if params[:start_date].present? && params[:end_date].present?
      start_date = Date.parse(params[:start_date])
      end_date = Date.parse(params[:end_date]).end_of_day
      transactions = transactions.where(created_at: start_date..end_date)
    end

    @transactions = transactions
      .order(created_at: :desc)
      .page(params[:page])
      .per(30)
  end

  def transaction
    @transactions = Transaction
      .includes(:bank, :transactionable)
      .order(created_at: :desc)
      .page(params[:page])
      .per(30)
  end

  private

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
