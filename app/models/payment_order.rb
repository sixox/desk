require 'csv'

class PaymentOrder < ApplicationRecord
  before_save :handle_secret_confirmations
  before_save :set_status

belongs_to :user
belongs_to :car_pi, class_name: 'CarImportRecord', optional: true
validate :validate_car_pi_assignment

def car_payment_visible_to?(user)
  return false unless user
  !mahramane? || user_id == user.id || user.vc? || user.ceo? || user.cob? || user.admin? ||
    (user.accounting? && user.is_manager)
end

def self.car_payment_visible_scope(user)
  return all if user.vc? || user.ceo? || user.cob? || user.admin? ||
    (user.accounting? && user.is_manager)
  where(mahramane: [nil, false]).or(where(user_id: user.id))
end

def hamed_confirmable_by?(user)
  return false unless user&.id == 15 && car_payment_visible_to?(user)
  return false if rejected_at.present? || status == 'rejected' || hamed_confirm?
  if car_pi_id.present?
    ['wait for confirm', 'wait for payment'].include?(status) && !receipt.attached?
  else
    [25, 30, 31].include?(user_id) && !coo_confirm?
  end
end

def self.hamed_queue_for(user)
  return none unless user.id == 15
  base = car_payment_visible_scope(user).where(hamed_confirm: [nil, false], rejected_at: nil)
  base = base.where.not(status: 'rejected').or(base.where(status: nil))
  legacy = base.where(car_pi_id: nil, user_id: [25, 30, 31], coo_confirm: [nil, false])
  cars = base.where.not(car_pi_id: nil).where(status: ['wait for confirm', 'wait for payment'])
  legacy.or(cars.where.not(id: ActiveStorage::Attachment.where(record_type: 'PaymentOrder', name: 'receipt').select(:record_id)))
end

def car_pi_locked?
  persisted? && %w[hamed_confirm coo_confirm ceo_confirm cob_confirm delivery_confirm].any? { |name| attribute_in_database(name) == true }
end

def validate_car_pi_assignment
  changing = will_save_change_to_car_pi_id?
  if changing && (car_pi_locked? || (persisted? && receipt.attached?))
    errors.add(:car_pi_id, 'cannot be changed after approval or payment')
    return
  end
  return if car_pi_id.blank?
  errors.add(:car_pi_id, 'must be an active car PI') if changing && !(car_pi&.dataset == 'PIs' && car_pi.active?)
  if [project_id, booking_id, ballance_id, spi_id, sci_id].any?(&:present?)
    errors.add(:car_pi_id, 'cannot be combined with ordinary project or inventory references')
  end
end
  belongs_to :project, optional: true
  belongs_to :sci, optional: true
  belongs_to :spi, optional: true
  belongs_to :ballance, optional: true
  belongs_to :booking, optional: true
  belongs_to :bank, optional: true
  has_one :rial_receipt, dependent: :destroy



  has_one_attached :document
  has_one_attached :receipt
  has_many :comments, as: :commentable, dependent: :destroy
  has_many :transactions, as: :transactionable


  attr_accessor :skip_coo_confirmation_requirement

  validates :currency, presence: true
  validates :amount, presence: true

  COST_TYPES = [
    "Packing",
    "Transport",
    "Customs & Port",
    "Freight",
    "Insurance",
    "Inspection",
    "Other Costs",
    "Internal Commission",
    "Foreign Commission"
  ].freeze

  validates :cost_type,
            inclusion: { in: COST_TYPES, allow_blank: true }



  # validate :coo_confirmation_requires_bank, unless: :skip_coo_confirmation_requirement

  scope :filtered_by_role, ->(actor) { joins(:user).where(users: { role: actor.role }) }

  # These names are deliberately kept at the database layer for historical data.
  # Former COO = new CEO; former CEO = new VC. No approvals are copied or erased.
  APPROVAL_STAGES = {
    manager: [:department_confirm, :department_confirmed_at, "Manager"],
    accounting: [:accounting_confirm, :accounting_confirmed_at, "Accounting"],
    ceo: [:coo_confirm, :coo_confirmed_at, "CEO"],
    vc: [:ceo_confirm, :ceo_confirmed_at, "VC"],
    cob: [:cob_confirm, :cob_confirmed_at, "COB"]
  }.freeze

  # Existing fully approved orders must not revert to pending on an unrelated edit,
  # even if an old version allowed the final pair to approve without earlier flags.
  def legacy_final_approval?
    persisted? &&
      ["wait for payment", "wait for delivery", "delivered"].include?(attribute_in_database("status")) &&
      ceo_confirm? && cob_confirm?
  end

  def approval_complete?
    APPROVAL_STAGES.values.all? { |column, _, _| public_send(column) == true } ||
      legacy_final_approval?
  end

  def approval_pending?
    rejected_at.blank? && status != "rejected" && !approval_complete?
  end

  def approval_step_for(actor)
    return unless actor && car_payment_visible_to?(actor) && approval_pending?

    unless department_confirm?
      return :manager if actor.payment_order_manager_roles.include?(user.role)
      return
    end
    unless accounting_confirm?
      return :accounting if actor.payment_order_accounting_approver?
      return
    end
    unless coo_confirm?
      return :ceo if actor.ceo?
      return
    end
    return :vc if actor.vc? && !ceo_confirm?
    return :cob if actor.cob? && !cob_confirm?
    nil
  end

  def confirmable_by?(actor)
    approval_step_for(actor).present?
  end

  # Call only while holding the order's row lock; the action and all UIs use
  # approval_step_for so a direct PATCH cannot skip a stage.
  def confirm_stage!(step, actor)
    raise ArgumentError, "Not authorized for this approval" unless step && approval_step_for(actor) == step
    flag, timestamp, = APPROVAL_STAGES.fetch(step)
    attributes = { flag => true, timestamp => Time.current }
    if step == :accounting && [29, 47].include?(actor.id)
      attributes[:shaghayegh_confirm] = true
    end
    update!(attributes)
  end

  # Keep old rejection codes intact (COO / CEO) for existing records and map their
  # displayed names to the new roles, using an unambiguous code for new rejections.
  def rejection_label
    { "COO" => "CEO", "CEO" => "VC", "CEO_NEW" => "CEO", "VC" => "VC" }
      .fetch(reject_by, reject_by)
  end

  def rejection_code_for(step)
    step == :ceo ? "CEO_NEW" : APPROVAL_STAGES.fetch(step).last
  end

  def self.confirmation_queue_for(actor)
    return none unless actor
    base = where(rejected_at: nil, status: ["wait for confirm", nil])
    ids = none
    manager_roles = actor.payment_order_manager_roles
    if manager_roles.any?
      department = base.where(department_confirm: [nil, false])
        .where(user_id: User.where(role: manager_roles).select(:id))
      ids = ids.or(department)
    end
    department_ready = base.where(department_confirm: true)
    if actor.payment_order_accounting_approver?
      ids = ids.or(department_ready.where(accounting_confirm: [nil, false]))
    end
    accounting_ready = department_ready.where(accounting_confirm: true)
    if actor.ceo?
      ids = ids.or(accounting_ready.where(coo_confirm: [nil, false]))
    end
    ceo_ready = accounting_ready.where(coo_confirm: true)
    ids = ids.or(ceo_ready.where(ceo_confirm: [nil, false])) if actor.vc?
    ids = ids.or(ceo_ready.where(cob_confirm: [nil, false])) if actor.cob?
    car_payment_visible_scope(actor).where(id: ids.select(:id))
  end

  def modifiable_by?(actor)
    actor && car_payment_visible_to?(actor) && !coo_confirm? &&
      (actor == user || actor.ceo?)
  end

  def accounting_manageable_by?(actor)
    actor && car_payment_visible_to?(actor) && (actor.accounting? || actor.admin?) &&
      !rejected_at && status != "rejected" && approval_complete?
  end

  def deliverable_by?(actor)
    actor && car_payment_visible_to?(actor) && status == "wait for delivery" &&
      approval_complete? && receipt.attached? && !rejected_at &&
      (actor == user || actor.ceo?)
  end

  scope :by_month, ->(selected_date) {
    where(created_at: selected_date.beginning_of_month..selected_date.end_of_month) if selected_date.present?
  }

  scope :by_status_and_currency, ->(status, currency) {
    query = where(status: status)
    query = query.where(currency: currency) if currency.present?
    query
  }

  scope :paid_by_currency, ->(selected_date = nil, currency) {
    by_status_and_currency(['delivered', 'wait for delivery'], currency)
    .by_month(selected_date)
  }

  scope :filtered_orders, ->(status, currency, selected_date) {
    by_status_and_currency(status, currency)
    .by_month(selected_date)
  }

  scope :by_status, ->(status) { where(status: status) }







  def set_status
    if !rejected_at
      if !approval_complete?
        self.status = "wait for confirm"
      else
        if !receipt.attached?
          self.status = "wait for payment"
        else
          if delivery_confirm
            self.status = "delivered"
          else
            self.status = "wait for delivery"
          end
        end
      end
    else
      self.status = "rejected"
    end
  end

  def self.ransackable_attributes(auth_object = nil)
  %w[id details amount]
end

def self.ransackable_associations(auth_object = nil)
  %w[project ballance]
end


  def self.to_csv
    attributes = [
      "reference", "amount", "from", "to", "receiver", "receiver_account", "details",
      "exchange_rate", "exchange_amount", "have_factor", "inserted", "payment_type",
      "department_confirm", "accounting_confirm", "vc_confirm", "status", "currency",
      "created_at", "is_rahkarsazan", "ceo_confirm", "delivery_confirm", "vc_confirmed_at",
      "ceo_confirmed_at", "department_confirmed_at", "accounting_confirmed_at", "delivered_at",
      "reject_by", "rejected_at", "bank", "hamed_confirm", "hamed_confirmed_at",
      "shaghayegh_confirm", "cob_confirm", "cob_confirmed_at", 
      "project", "supplier_ci", "supplier_pi", "inventory", "booking", "user"
    ]

    CSV.generate(headers: true) do |csv|
      csv << attributes

      all.find_each do |payment_order|
        csv << [
          payment_order.reference,
          payment_order.amount,
          payment_order.from,
          payment_order.to,
          payment_order.receiver,
          payment_order.receiver_account,
          payment_order.details,
          payment_order.exchange_rate,
          payment_order.exchange_amount,
          payment_order.have_factor,
          payment_order.inserted,
          payment_order.payment_type,
          payment_order.department_confirm,
          payment_order.accounting_confirm,
          payment_order.ceo_confirm,
          payment_order.status,
          payment_order.currency,
          payment_order.created_at,
          payment_order.is_rahkarsazan,
          payment_order.coo_confirm,
          payment_order.delivery_confirm,
          payment_order.ceo_confirmed_at,
          payment_order.coo_confirmed_at,
          payment_order.department_confirmed_at,
          payment_order.accounting_confirmed_at,
          payment_order.delivered_at,
          payment_order.rejection_label,
          payment_order.rejected_at,
          payment_order.bank&.name,
          payment_order.hamed_confirm,
          payment_order.hamed_confirmed_at,
          payment_order.shaghayegh_confirm,
          payment_order.cob_confirm,
          payment_order.cob_confirmed_at,
          payment_order.project&.number,
          payment_order.sci&.number,
          payment_order.spi&.number,
          payment_order.ballance&.number,
          payment_order.booking&.number,
          payment_order.user&.name
        ]
      end
    end
  end

  private

  # def coo_confirmation_requires_bank
  #   if coo_confirm && bank.blank? 
  #     errors.add(:bank, "must be present before COO confirmation")
  #   end
  # end

  def handle_secret_confirmations
    return unless mahramane?

    # Preserve existing Secret-order exception: Manager, Accounting and CEO are automatic.
    self.coo_confirm = true
    self.department_confirm = true
    self.accounting_confirm = true

    # Ensure timestamps are set only if not already set
    self.coo_confirmed_at ||= Time.now
    self.department_confirmed_at ||= Time.now
    self.accounting_confirmed_at ||= Time.now
  end



 








end
