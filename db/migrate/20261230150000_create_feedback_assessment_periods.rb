class CreateFeedbackAssessmentPeriods < ActiveRecord::Migration[7.0]
  # Migration-local models: never run the application's callbacks on old forms.
  class LegacyAssessment < ActiveRecord::Base
    self.table_name = "feedback_assessments"
    self.lock_optimistically = false
  end

  class LegacyPeriod < ActiveRecord::Base
    self.table_name = "feedback_assessment_periods"
  end

  def up
    create_table :feedback_assessment_periods do |t|
      t.string :title, limit: 180, null: false
      t.references :created_by, null: false, foreign_key: { to_table: :users }
      t.timestamps
    end

    add_reference :feedback_assessments, :feedback_assessment_period,
                  null: true, foreign_key: true, index: { name: "idx_feedback_assessments_period" }

    LegacyAssessment.reset_column_information
    LegacyPeriod.reset_column_information

    # V1 already grouped by exact title. Preserve that grouping, every ID,
    # questionnaire snapshot, answer, timestamp, and optimistic lock version.
    LegacyAssessment.transaction do
      periods_by_title = {}
      LegacyAssessment.select(:id, :title, :created_by_id, :created_at).find_each do |form|
        period_id = periods_by_title[form.title] ||= LegacyPeriod.create!(
          title: form.title,
          created_by_id: form.created_by_id,
          created_at: form.created_at,
          updated_at: form.created_at
        ).id
        LegacyAssessment.where(id: form.id).update_all(feedback_assessment_period_id: period_id)
      end
    end

    change_column_null :feedback_assessments, :feedback_assessment_period_id, false
  end

  def down
    remove_reference :feedback_assessments, :feedback_assessment_period,
                     foreign_key: true, index: { name: "idx_feedback_assessments_period" }
    drop_table :feedback_assessment_periods
  end
end
