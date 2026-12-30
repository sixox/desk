class FeedbackAssessmentPeriod < ApplicationRecord
  belongs_to :created_by, class_name: "User"
  has_many :feedback_assessments, inverse_of: :feedback_assessment_period, autosave: false, validate: false, dependent: :restrict_with_error

  before_validation :normalize_title, on: :create
  validates :title, presence: true, length: { maximum: 180 }, uniqueness: true
  validates :created_by, presence: true
  validate :immutable_title, on: :update

  private

  def normalize_title
    self.title = title.to_s.strip
  end

  def immutable_title
    if will_save_change_to_title? || will_save_change_to_created_by_id?
      errors.add(:base, "عنوان و ایجادکننده دوره پس از ثبت قابل تغییر نیست.")
    end
  end
end
