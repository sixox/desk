require "set"

# All rows belong to one real period. A bad or duplicate row rolls the entire
# batch back, including a new period. Existing forms and answers are untouched.
class FeedbackAssessmentBatch
  MAX_ROWS = 200

  attr_reader :period, :assignments, :errors

  def initialize(period:, actor:, rows:)
    @period = period
    @actor = actor
    @errors = []
    @too_many = rows.size > MAX_ROWS
    @assignments = rows.first(MAX_ROWS).map do |row|
      FeedbackAssessment.new(
        feedback_assessment_period: period, created_by: actor,
        filler_id: row["filler_id"], subject_id: row["subject_id"],
        form_type: row["form_type"], reviewer_relationship: row["reviewer_relationship"]
      )
    end
  end

  def save
    unless FeedbackAssessmentAccess.create?(@actor)
      errors << "مجوز ایجاد فرم ارزیابی وجود ندارد."
      return false
    end
    if @too_many
      errors << "در هر مرحله حداکثر #{MAX_ROWS} فرم را ثبت کنید."
      return false
    end

    was_new = period.new_record?
    if !was_new && assignments.empty?
      errors << "حداقل یک فرم برای افزودن انتخاب کنید."
      return false
    end

    # Validate all rows so HR sees every incomplete/incorrect assignment at once.
    valid = was_new ? period.valid? : true
    assignments.each_with_index do |record, index|
      next if record.valid?
      errors << "ردیف #{index + 1}: #{record.errors.full_messages.join('، ')}"
      valid = false
    end
    return false unless valid

    saved = false
    FeedbackAssessment.transaction do
      period.save! if was_new
      period.lock!
      existing = period.feedback_assessments.pluck(:filler_id, :subject_id, :form_type).to_set
      assignments.each_with_index do |record, index|
        key = [record.filler_id, record.subject_id, record.form_type]
        if existing.include?(key)
          errors << "ردیف #{index + 1}: این ارزیاب، ارزیابی‌شونده و نوع فرم قبلاً در این دوره ثبت شده است."
        else
          existing.add(key)
        end
      end
      raise ActiveRecord::Rollback if errors.any?

      assignments.each { |record| record.save! }
      saved = true
    end
    saved
  rescue ActiveRecord::RecordInvalid => error
    errors << error.record.errors.full_messages.join("، ")
    false
  end
end
