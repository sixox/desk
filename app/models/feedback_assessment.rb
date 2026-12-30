require "json"

class FeedbackAssessment < ApplicationRecord
  belongs_to :feedback_assessment_period, inverse_of: :feedback_assessments
  belongs_to :filler, class_name: "User"
  belongs_to :subject, class_name: "User"
  belongs_to :created_by, class_name: "User"

  scope :submitted, -> { where.not(submitted_at: nil) }
  scope :pending, -> { where(submitted_at: nil) }
  scope :assigned_to, ->(user) { where(filler_id: user.id) }

  before_validation :initialize_questionnaire, on: :create
  before_validation :normalize_assignment, on: :create
  validates :feedback_assessment_period, :filler, :subject, :created_by, presence: true
  validates :title, presence: true, length: { maximum: 180 }
  validates :form_type, inclusion: { in: FeedbackAssessmentQuestionnaire::TYPES.keys }
  validates :reviewer_relationship, inclusion: { in: FeedbackAssessmentQuestionnaire::RELATIONSHIPS.keys }, allow_nil: true
  validate :relationship_consistency
  validate :validate_payloads
  validate :immutable_assignment, on: :update

  def questions
    JSON.parse(questions_payload.presence || "[]")
  end

  def answers
    JSON.parse(answers_payload.presence || "{}")
  end

  def submitted?
    submitted_at.present?
  end

  def status_key
    return "submitted" if submitted?
    answers.empty? ? "pending" : "draft"
  end

  def question_count
    questions.size
  end

  def answered_count
    answers.size
  end

  # Only the assigned filler may call this operation; authorization is checked
  # both by the caller and against the record under the row lock.
  # Each save replaces the full form state. Empty radios are omitted from drafts.
  # A final submission is immutable, including on concurrent requests.
  def record_response(actor:, values:, finalize:, missing_as_unobserved:, expected_version:)
    with_lock do
      errors.clear
      if !FeedbackAssessmentAccess.fill?(actor, self) || submitted?
        errors.add(:base, "این فرم دیگر قابل ویرایش نیست.")
        next false
      end
      unless expected_version.to_s.match?(/\A\d+\z/) && expected_version.to_i == lock_version
        errors.add(:base, "نسخه فرم تغییر کرده است. آخرین نسخه بارگذاری شد؛ لطفاً پاسخ‌ها را دوباره بررسی کنید.")
        next false
      end

      codes = questions.map { |question| question.fetch("code") }
      unless values.is_a?(Hash) && values.keys.all? { |key| codes.include?(key.to_s) } &&
             values.values.all? { |value| value.is_a?(String) && (value.empty? || FeedbackAssessmentQuestionnaire::RATINGS.key?(value)) }
        errors.add(:base, "پاسخ ارسال‌شده معتبر نیست.")
        next false
      end

      response = values.each_with_object({}) do |(key, value), result|
        result[key.to_s] = value unless value.empty?
      end
      missing = codes - response.keys
      if finalize && missing.any?
        if missing_as_unobserved
          missing.each { |code| response[code] = "na" }
        else
          # Keep the attempted answers in memory for the 422 form render,
          # but never save a partially finalized response.
          self.answers_payload = JSON.generate(response)
          errors.add(:base, "#{missing.size} پرسش بدون پاسخ است. آن‌ها را پاسخ دهید یا گزینه ثبت موارد بی‌پاسخ به‌عنوان مشاهده‌نشده را فعال کنید.")
          next false
        end
      end

      self.answers_payload = JSON.generate(response)
      self.submitted_at = Time.current if finalize
      save
    end
  end

  private

  def initialize_questionnaire
    return unless FeedbackAssessmentQuestionnaire::TYPES.key?(form_type)
    self.questionnaire_version = FeedbackAssessmentQuestionnaire::VERSION
    self.questions_payload = JSON.generate(FeedbackAssessmentQuestionnaire.for_type(form_type))
    self.answers_payload = "{}"
    self.submitted_at = nil
  end

  def normalize_assignment
    self.title = feedback_assessment_period&.title.to_s.strip
    self.reviewer_relationship = reviewer_relationship.presence
    self.reviewer_relationship = "self" if filler_id.present? && filler_id == subject_id
  end

  def relationship_consistency
    if reviewer_relationship == "self" && filler_id != subject_id
      errors.add(:reviewer_relationship, "برای خودارزیابی، ارزیاب و ارزیابی‌شونده باید یک نفر باشند.")
    end
  end

  def validate_payloads
    bank = questions
    response = answers
    codes = bank.map { |question| question.fetch("code") }
    unless bank.is_a?(Array) && codes.any? && codes.uniq.size == codes.size &&
           response.is_a?(Hash) && (response.keys - codes).empty? &&
           response.values.all? { |value| FeedbackAssessmentQuestionnaire::RATINGS.key?(value) }
      errors.add(:base, "ساختار پرسشنامه یا پاسخ‌ها معتبر نیست.")
    end
    if submitted? && (codes - response.keys).any?
      errors.add(:base, "فرم نهایی باید پاسخ یا وضعیت مشاهده‌نشده برای تمام پرسش‌ها داشته باشد.")
    end
  rescue JSON::ParserError, TypeError, NoMethodError, KeyError
    errors.add(:base, "ساختار پرسشنامه یا پاسخ‌ها معتبر نیست.")
  end

  def immutable_assignment
    fixed = %w[feedback_assessment_period_id title filler_id subject_id created_by_id form_type reviewer_relationship questionnaire_version questions_payload]
    if fixed.any? { |attribute| will_save_change_to_attribute?(attribute) }
      errors.add(:base, "مشخصات و نوع پرسشنامه پس از ایجاد قابل تغییر نیست.")
    end
    if submitted_at_in_database.present? && (will_save_change_to_answers_payload? || will_save_change_to_submitted_at?)
      errors.add(:base, "فرم نهایی قابل تغییر نیست.")
    end
  end
end
