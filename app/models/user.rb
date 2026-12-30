class User < ApplicationRecord
  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable and :omniauthable
  devise :database_authenticatable, :registerable,
  :recoverable, :rememberable, :validatable, :trackable



  has_many :payment_orders
  has_many :vacations
  has_many :customers
  has_many :pis
  has_many :cis
  has_many :spis
  has_many :suppliers
  has_many :scis
  has_many :notifications
  has_many :comments
  has_many :clients
  has_many :reports
  has_many :prices
  has_many :historical_prices, dependent: :destroy
  has_many :generated_documents

  has_many :sent_messages, class_name: 'Message', foreign_key: :sender_id
  has_many :received_messages, class_name: 'Message', foreign_key: :receiver_id
  has_many :message_observers, foreign_key: :observer_id
  has_many :observed_messages, through: :message_observers, source: :message
  has_many :acts

    # This association represents the forms that are about the user
  has_many :assessment_forms_as_user, class_name: 'AssessmentForm', foreign_key: 'user_id', dependent: :destroy

  # This association represents the forms the user is filling out (filler role)
  has_many :assessment_forms_as_filler, class_name: 'AssessmentForm', foreign_key: 'filler_id', dependent: :destroy
  has_many :satisfaction_forms, dependent: :destroy
  has_many :satisfactions, through: :satisfaction_forms

  has_many :message_tags, dependent: :destroy
  has_many :tagged_messages, through: :message_tags, source: :message
  has_many :kpi_lists, dependent: :destroy

  has_many :stakeholder_survey_forms, dependent: :destroy
  has_many :quarterly_evaluations, dependent: :destroy

  has_many :experiences
  has_many :experience_visits, dependent: :destroy
  has_many :visited_experiences, through: :experience_visits, source: :experience

  has_many :candidate_evaluations, foreign_key: :user_id, inverse_of: :user, dependent: :nullify
  has_many :leads, foreign_key: :owner_id, inverse_of: :owner, dependent: :nullify
  has_many :assigned_tasks,
           class_name: "LeadTask",
           foreign_key: :assigned_to_id,
           dependent: :nullify

  has_many :remote_days, dependent: :destroy
  has_one :wdms_employee_mapping, dependent: :destroy
  has_one :salary_profile, dependent: :destroy
  has_one  :user_manager_mapping, dependent: :destroy
  has_many :managed_mappings, class_name: "UserManagerMapping", foreign_key: :manager_id, dependent: :destroy

  has_many :managed_users, through: :managed_mappings, source: :user
  has_many :manual_entries
  has_many :overtime_entries, dependent: :destroy
  has_many :overtime_requests, class_name: "OvertimeEntry", dependent: :destroy
  has_many :salary_archives
  has_many :member_documents, dependent: :destroy
  has_many :missions



  # مدیر این کاربر:
  def manager_user
    user_manager_mapping&.manager || self
  end

  # زیرمجموعه‌های این مدیر:
  # اگر کسی mapping نداشته باشه و خودش مدیر خودش باشه، زیرمجموعه کسی حساب نمیشه مگر mapping داشته باشد.
  def direct_reports
    managed_users
  end





  def active_wdms_mapping
    wdms_employee_mappings.find_by(active: true)
  end

  def emp_code
    active_wdms_mapping&.emp_code
  end

  def device_serial
    active_wdms_mapping&.device_serial
  end








  has_one_attached :signature






  enum role: {
    admin: 'admin',
    accounting: 'accounting',
    marketing: 'marketing',
    sales: 'sales',
    ceo: 'ceo',
    vc: 'vc',
    hr: 'hr',
    procurement: 'procurement',
    exchange: 'exchange',
    board: 'board',
    cob: 'cob' ,
    logistics: 'logistics',
    investment: 'investment'   
  }


  PROFILE_TITLE = [
    'Accounting',
    'Marketing Manger',
    'Marketing',
    'Accountant Manager',
    'procurement',
    'Procurement Manager',
    'Sales',
    'Sales Manager',
    'Operation',
    'Operation Manager',
    'HR',
    'CEO',
    'VC',
    'general',
    'sales',
    'masoud',
    'logestic',
    'exchange'
  ].freeze

  FOUNDERS = [
    { id: 7, name: 'سهیل جمشیدی' },
    { id: 3, name: 'صفار محمدی' }
  ].freeze

  # CEO inherits ordinary Procurement access without changing the Procurement role.
  def procurement_access?
    procurement? || ceo?
  end

  # Used for departmental approval/queues after the old Procurement manager moves to CEO.
  def payment_order_manager_roles
    return %w[procurement ceo] if ceo?
    return [role] if is_manager? || vc? || cob? || payment_order_accounting_approver?

    []
  end

  def payment_order_accounting_approver?
    accounting? && (is_manager? || [29, 47].include?(id))
  end

  def payment_order_confirmation_access?
    is_manager? || ceo? || vc? || cob? || accounting? || id == 15
  end

  scope :managers_for_role, ->(role) {
    if %w[procurement ceo].include?(role.to_s)
      where(role: 'ceo')
    else
      where(role: role, is_manager: true)
    end
  }

  def can_review_quarterly_evaluation?(subject)
    ceo? || (vc? && subject.ceo?) || (id == 17 && subject.id == 8)
  end



  def name
    "#{first_name} #{last_name}".strip
  end

  scope :by_name, -> {
    order(Arel.sql("COALESCE(first_name,'') ASC, COALESCE(last_name,'') ASC"))
  }
  
  def self.ransackable_attributes(auth_object = nil)
    ['first_name', 'last_name']
  end

  def self.ransackable_associations(auth_object = nil)
    []
  end


end
