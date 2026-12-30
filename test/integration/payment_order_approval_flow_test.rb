require "test_helper"
require "securerandom"

class PaymentOrderApprovalFlowTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  def setup
    @requester = make_user("sales")
    @manager = make_user("sales", true)
    @accountant = make_user("accounting", true)
    @ceo = make_user("ceo")
    @vc = make_user("vc")
    @cob = make_user("cob")
    @order = PaymentOrder.create!(user: @requester, currency: "rial", amount: 123)
  end

  test "only the active role can issue an approval PATCH and update cannot forge flags" do
    sign_in @vc
    patch confirm_payment_order_path(@order)
    assert_response :forbidden
    patch reject_payment_order_path(@order)
    assert_response :forbidden

    sign_in @requester
    patch delivered_payment_order_path(@order)
    assert_response :forbidden
    patch payment_order_path(@order), params: { payment_order: {
      details: "Changed", department_confirm: true, accounting_confirm: true,
      coo_confirm: true, ceo_confirm: true, cob_confirm: true, status: "wait for payment"
    } }
    assert_response :see_other
    assert_equal "wait for confirm", @order.reload.status
    assert_not @order.department_confirm?

    [@manager, @accountant, @ceo, @vc, @cob].each do |actor|
      sign_in actor
      patch confirm_payment_order_path(@order)
      assert_response :see_other
    end
    assert_equal "wait for payment", @order.reload.status

    patch confirm_payment_order_path(@order)
    assert_response :forbidden
  end

  test "rejection is recorded for the actual active approval stage" do
    sign_in @manager
    patch confirm_payment_order_path(@order)
    assert_response :see_other
    sign_in @accountant
    patch confirm_payment_order_path(@order)
    assert_response :see_other
    sign_in @ceo
    patch reject_payment_order_path(@order)
    assert_response :see_other
    assert_equal "CEO", @order.reload.rejection_label
    assert_equal "rejected", @order.status
    assert @order.rejected_at
    sign_in @vc
    patch confirm_payment_order_path(@order)
    assert_response :forbidden
  end

  private

  def make_user(role, manager = false)
    User.create!(role: role, is_manager: manager, first_name: role, last_name: "Test",
                 email: "workflow-#{SecureRandom.hex(8)}@example.test", password: "TestPassword123!")
  end
end
