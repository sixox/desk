class CreateSatisfactionSurveyVersions < ActiveRecord::Migration[7.0]
  class LegacyForm < ActiveRecord::Base
    self.table_name = "satisfaction_forms"
  end

  class LegacyQuestion < ActiveRecord::Base
    self.table_name = "satisfactions"
  end

  class LegacyUser < ActiveRecord::Base
    self.table_name = "users"
  end

  class ArchiveRow < ActiveRecord::Base
    self.table_name = "satisfaction_archive_answers"
  end

  def up
    create_table :satisfaction_archive_answers do |t|
      t.bigint :legacy_form_id, null: false
      t.bigint :legacy_question_id, null: false
      t.bigint :user_id, null: false
      t.string :respondent_name
      t.integer :year
      t.integer :period
      t.string :category, null: false
      t.text :question, null: false
      t.integer :answer
      t.datetime :original_created_at
      t.datetime :original_updated_at
    end
    add_index :satisfaction_archive_answers, :legacy_form_id, unique: true
    add_index :satisfaction_archive_answers, [:year, :period], name: "idx_satisfaction_archive_period"
    add_index :satisfaction_archive_answers, :user_id

    # Snapshot every old record, including unanswered rows. Original tables are untouched.
    legacy = LegacyForm
    questions = LegacyQuestion
    users = LegacyUser
    archive = ArchiveRow
    [legacy, questions, users, archive].each(&:reset_column_information)
    legacy.find_in_batches(batch_size: 500) do |batch|
      question_map = questions.where(id: batch.map(&:satisfaction_id)).index_by(&:id)
      user_map = users.where(id: batch.map(&:user_id)).index_by(&:id)
      rows = batch.map do |form|
        question = question_map.fetch(form.satisfaction_id)
        user = user_map.fetch(form.user_id)
        { legacy_form_id: form.id, legacy_question_id: question.id,
          user_id: user.id, respondent_name: [user.first_name, user.last_name].compact.join(" ").strip,
          year: form.year, period: form.period, category: question.category,
          question: question.question, answer: form.answer,
          original_created_at: form.created_at, original_updated_at: form.updated_at }
      end
      archive.insert_all!(rows)
    end
    raise "Satisfaction archive count mismatch" unless archive.count == legacy.count

    create_table :satisfaction_survey_periods do |t|
      t.integer :year, null: false
      t.integer :half, null: false
      t.json :questions, null: false
      t.integer :active_slot
      t.references :activated_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.datetime :closed_at
      t.timestamps
    end
    add_index :satisfaction_survey_periods, [:year, :half], unique: true
    # A unique nullable slot ensures only one period is active, even concurrently.
    add_index :satisfaction_survey_periods, :active_slot, unique: true
    add_check_constraint :satisfaction_survey_periods, "active_slot IS NULL OR active_slot = 1", name: "satisfaction_active_slot_valid"

    create_table :satisfaction_survey_responses do |t|
      t.references :satisfaction_survey_period, null: false, foreign_key: true, index: false
      t.references :user, foreign_key: { on_delete: :nullify }
      t.string :respondent_name
      t.json :answers, default: {}, null: false
      t.timestamps
    end
    add_index :satisfaction_survey_responses, [:satisfaction_survey_period_id, :user_id], unique: true, name: "idx_satisfaction_response_once"
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "This migration preserves survey history; export new survey responses before any manual rollback."
  end
end
