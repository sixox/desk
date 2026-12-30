class TransfersController < ApplicationController
  before_action :authenticate_user!
  before_action :set_transfer, only: %i[ confirm reject ] 


  def export
    csv_data = Transaction.to_csv
    send_data csv_data, filename: "transactions-#{Date.today}.csv", type: "text/csv"
  end
  
  def new
    @transfer = Transfer.new
    @banks = Bank.all
  end

  def create
    @transfer = Transfer.new(transfer_params)
    @banks = Bank.all
    respond_to do |format|
      if @transfer.save
        format.html { redirect_to banks_path, notice: 'Transfer was successfully created' }
      else
        render :new
      end

    end
  end

  def confirm
    @transfer.with_lock do
      return head :forbidden unless @transfer.confirmable_by?(current_user)
      if current_user.vc?
        @transfer.confirmed = true
        @transfer.confirmed_at = Time.current

        if @transfer.valid?
          @transfer.withdraw_from_bank.decrement!(:account_balance, @transfer.withdraw_amount)
          @transfer.deposited_to_bank.increment!(:account_balance, @transfer.deposited_amount)
          @transfer.save!

          @transfer.transactions.create!(
            withdrawal_amount: @transfer.withdraw_amount,
            bank: @transfer.withdraw_from_bank,
            balance_before_transaction: @transfer.withdraw_from_bank.account_balance.to_i + @transfer.withdraw_amount.to_i,
            balance_after_transaction: @transfer.withdraw_from_bank.account_balance.to_i
          )
          @transfer.transactions.create!(
            deposit_amount: @transfer.deposited_amount,
            bank: @transfer.deposited_to_bank,
            balance_before_transaction: @transfer.deposited_to_bank.account_balance.to_i - @transfer.deposited_amount.to_i,
            balance_after_transaction: @transfer.deposited_to_bank.account_balance.to_i
          )
        else
          @banks = Bank.all
          return render :new, status: :unprocessable_entity
        end
      else
        @transfer.update!(coo_confirmed: true, coo_confirmed_at: Time.current)
      end
    end
    redirect_to banks_path, notice: "Transfer confirmed successfully", status: :see_other
  rescue ActiveRecord::RecordInvalid
    @banks = Bank.all
    render :new, status: :unprocessable_entity
  end

  def reject
    @transfer.with_lock do
      return head :forbidden unless @transfer.confirmable_by?(current_user)
      @transfer.update!(rejected: true, rejected_at: Time.current)
    end
    redirect_to banks_path, notice: "Transfer was rejected successfully", status: :see_other
  rescue ActiveRecord::RecordInvalid
    @banks = Bank.all
    render :new, status: :unprocessable_entity
  end

  private

  def set_transfer
    @transfer = Transfer.find(params[:id])
  end

  def transfer_params
    params.require(:transfer).permit(:withdraw_from, :withdraw_amount, :deposited_to, :deposited_amount, :wage, :document)
  end
end
