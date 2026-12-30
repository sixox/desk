class CreateFeedbackAssessments < ActiveRecord::Migration[7.0]
  def change
    create_table :feedback_assessments do |t|
      t.string :title, null: false, limit: 180
      t.references :filler, null: false, foreign_key: { to_table: :users }
      t.references :subject, null: false, foreign_key: { to_table: :users }
      t.references :created_by, null: false, foreign_key: { to_table: :users }
      t.string :form_type, null: false, limit: 32
      t.string :reviewer_relationship, limit: 24
      t.string :questionnaire_version, null: false, limit: 50
      t.text :questions_payload, null: false
      t.text :answers_payload, null: false
      t.datetime :submitted_at
      t.integer :lock_version, default: 0, null: false
      t.timestamps
    end

    add_index :feedback_assessments, [:filler_id, :submitted_at], name: "idx_feedback_assessments_filler_status"
    add_index :feedback_assessments, [:subject_id, :submitted_at], name: "idx_feedback_assessments_subject_status"
    add_index :feedback_assessments, :title
  end
end
