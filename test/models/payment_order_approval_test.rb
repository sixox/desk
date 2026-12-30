require "test_helper"
require "securerandom"

class PaymentOrderApprovalTest < ActiveSupport::TestCase
  def setup
    @requester = make_user("sales")
    @manager = make_user("sales", true)
    @unrelated_manager = make_user("logistics", true)
    @accounting = make_user("accounting", true)
    @ordinary_accounting = make_user("accounting")
    @ceo = make_user("ceo")
    @vc = make_user("vc")
    @cob = make_user("cob")
    @procurement_manager = make_user("procurement", true)
    @admin = make_user("admin")
    @order = make_order(@requester)
  end

  def test_strict_sequential_approvals_and_two_independent_final_approvers
    assert_stage(@manager, :manager)
    deny(@accounting, @ceo, @vc, @cob, @unrelated_manager, @procurement_manager, @admin)
    approve(@manager, :manager)
    assert_stage(@accounting, :accounting)
    deny(@manager, @ceo, @vc, @cob, @ordinary_accounting)
    approve(@accounting, :accounting)
    assert_stage(@ceo, :ceo)
    deny(@accounting, @vc, @cob, @procurement_manager)
    approve(@ceo, :ceo)
    assert_stage(@vc, :vc)
    assert_stage(@cob, :cob)
    approve(@cob, :cob)
    assert_stage(@vc, :vc)
    assert_equal "wait for confirm", @order.status
    assert_not @order.accounting_manageable_by?(@accounting)
    approve(@vc, :vc)
    assert_equal "wait for payment", @order.status
    assert @order.accounting_manageable_by?(@accounting)
    deny(@manager, @accounting, @ceo, @vc, @cob)
    assert @order.reload.coo_confirmed_at
    assert @order.ceo_confirmed_at
    assert @order.cob_confirmed_at
  end

  def test_vc_can_approve_before_cob
    @order.update!(department_confirm: true, accounting_confirm: true, coo_confirm: true)
    approve(@vc, :vc)
    assert_equal "wait for confirm", @order.status
    approve(@cob, :cob)
    assert_equal "wait for payment", @order.status
  end

  def test_ceo_retains_procurement_department_manager_approval
    @order = make_order(make_user("procurement"))
    assert_stage(@ceo, :manager)
    assert @ceo.procurement_access?
    assert_not @ceo.is_manager?
    approve(@ceo, :manager)
    deny(@ceo)
    approve(@accounting, :accounting)
    approve(@ceo, :ceo)
    assert_equal "wait for confirm", @order.status
  end

  def test_rejection_stops_all_approval_and_payment
    approve(@manager, :manager)
    @order.update!(reject_by: @order.rejection_code_for(:accounting), rejected_at: Time.current)
    assert_equal "rejected", @order.reload.status
    assert_equal "Accounting", @order.rejection_label
    deny(@manager, @accounting, @ceo, @vc, @cob)
    assert_not @order.accounting_manageable_by?(@accounting)
  end

  def test_secret_exception_and_confidentiality
    @order = make_order(@requester, mahramane: true)
    assert @order.department_confirm?
    assert @order.accounting_confirm?
    assert @order.coo_confirm?
    assert @order.car_payment_visible_to?(@ceo)
    assert @order.car_payment_visible_to?(@vc)
    assert_not @order.car_payment_visible_to?(@procurement_manager)
    assert_stage(@vc, :vc)
    assert_stage(@cob, :cob)
    deny(@manager, @accounting, @ceo, @procurement_manager)
  end

  def test_historical_flags_are_not_overwritten
    @order.update!(department_confirm: true, accounting_confirm: false, coo_confirm: true,
                   coo_confirmed_at: 4.days.ago)
    original = @order.coo_confirmed_at
    deny(@ceo, @vc, @cob)
    approve(@accounting, :accounting)
    assert_equal original, @order.reload.coo_confirmed_at
    assert_stage(@vc, :vc)
    # Historic approvals in an already-approved status are not reopened.
    @order.update_columns(status: "wait for payment", department_confirm: false,
                          ceo_confirm: true, cob_confirm: true)
    assert @order.reload.approval_complete?
    @order.update!(details: "Historic payment")
    assert_equal "wait for payment", @order.reload.status
  end

  def test_approval_cannot_be_applied_out_of_order
    assert_raises(ArgumentError) { @order.confirm_stage!(:vc, @vc) }
    assert_not @order.reload.ceo_confirm?
  end

  def test_role_transfers_for_assessments_and_transfers
    assert FeedbackAssessmentAccess.results?(@ceo)
    assert_not FeedbackAssessmentAccess.results?(@vc)
    assert_not FeedbackAssessmentAccess.results?(@procurement_manager)
    assert_not FeedbackAssessmentAccess.create?(@ceo)
    transfer = Transfer.new
    assert transfer.confirmable_by?(@ceo)
    assert_not transfer.confirmable_by?(@vc)
    assert_not transfer.confirmable_by?(@procurement_manager)
    transfer.coo_confirmed = true
    assert transfer.confirmable_by?(@vc)
    assert_not transfer.confirmable_by?(@ceo)
    transfer.confirmed = true
    assert_not transfer.confirmable_by?(@vc)
  end

  private

  def make_user(role, manager = false)
    User.create!(role: role, is_manager: manager, first_name: role, last_name: "Test",
                 email: "role-#{SecureRandom.hex(8)}@example.test", password: "TestPassword123!")
  end

  def make_order(actor, **attrs)
    PaymentOrder.create!(user: actor, currency: "rial", amount: 100, **attrs)
  end

  def assert_stage(actor, expected)
    assert_equal expected, @order.approval_step_for(actor)
    assert PaymentOrder.confirmation_queue_for(actor).exists?(@order.id)
  end

  def deny(*actors)
    actors.each do |actor|
      assert_nil @order.approval_step_for(actor), "Unexpected approval for #{actor.role}"
      assert_not PaymentOrder.confirmation_queue_for(actor).exists?(@order.id), "Unexpected queue for #{actor.role}"
    end
  end

  def approve(actor, step)
    assert_stage(actor, step)
    @order.with_lock { @order.confirm_stage!(step, actor) }
    @order.reload
  end
end
