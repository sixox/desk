class AddPaidAtToPaymentOrders < ActiveRecord::Migration[7.0]
  def change
    add_column :payment_orders, :paid_at, :datetime, null: true
  end
end