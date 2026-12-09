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
    # MySQL may retain DDL and committed archive batches after a failed migration.
    # Resume without deleting any existing records or tables.
    unless table_exists?(:satisfaction_archive_answers)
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
    end
    unless index_exists?(:satisfaction_archive_answers, :legacy_form_id, unique: true)
      add_index :satisfaction_archive_answers, :legacy_form_id, unique: true
    end
    unless index_exists?(:satisfaction_archive_answers, [:year, :period], name: "idx_satisfaction_archive_period")
      add_index :satisfaction_archive_answers, [:year, :period], name: "idx_satisfaction_archive_period"
    end
    unless index_exists?(:satisfaction_archive_answers, :user_id)
      add_index :satisfaction_archive_answers, :user_id
    end

    # Preserve snapshots already written; copy only missing legacy rows.
    legacy = LegacyForm
    questions = LegacyQuestion
    users = LegacyUser
    archive = ArchiveRow
    [legacy, questions, users, archive].each(&:reset_column_information)
    legacy.find_in_batches(batch_size: 500) do |batch|
      question_map = questions.where(id: batch.map(&:satisfaction_id)).index_by(&:id)
      user_map = users.where(id: batch.map(&:user_id)).index_by(&:id)
      existing = archive.where(legacy_form_id: batch.map(&:id)).index_by(&:legacy_form_id)
      rows = batch.filter_map do |form|
        question = question_map.fetch(form.satisfaction_id)
        user = user_map.fetch(form.user_id)
        row = { legacy_form_id: form.id, legacy_question_id: question.id,
          user_id: user.id, respondent_name: [user.first_name, user.last_name].compact.join(" ").strip,
          year: form.year, period: form.period, category: question.category,
          question: question.question, answer: form.answer,
          original_created_at: form.created_at, original_updated_at: form.updated_at }
        if (saved = existing[form.id])
          # Never silently overwrite historical snapshots. Stop if core data changed.
          keys = %i[legacy_question_id user_id year period category question answer]
          unless keys.all? { |key| saved.public_send(key) == row.fetch(key) }
            raise "Archived satisfaction row differs from legacy form #{form.id}; investigate before continuing."
          end
          next
        end
        row
      end
      archive.insert_all!(rows) unless rows.empty?
    end
    raise "Satisfaction archive count mismatch" unless archive.count == legacy.count

    unless table_exists?(:satisfaction_survey_periods)
      create_table :satisfaction_survey_periods do |t|
        t.integer :year, null: false
        t.integer :half, null: false
        t.json :questions, null: false
        t.integer :active_slot
        t.references :activated_by, foreign_key: { to_table: :users, on_delete: :nullify }
        t.datetime :closed_at
        t.timestamps
      end
    end
    unless index_exists?(:satisfaction_survey_periods, [:year, :half], unique: true)
      add_index :satisfaction_survey_periods, [:year, :half], unique: true
    end
    unless index_exists?(:satisfaction_survey_periods, :active_slot, unique: true)
      add_index :satisfaction_survey_periods, :active_slot, unique: true
    end
    if connection.supports_check_constraints?
  existing_constraints = connection.check_constraints(:satisfaction_survey_periods)

  unless existing_constraints.any? { |constraint| constraint.name == "satisfaction_active_slot_valid" }
    add_check_constraint :satisfaction_survey_periods,
      "active_slot IS NULL OR active_slot = 1",
      name: "satisfaction_active_slot_valid"
  end
end

    unless table_exists?(:satisfaction_survey_responses)
      create_table :satisfaction_survey_responses do |t|
        t.references :satisfaction_survey_period, null: false, foreign_key: true, index: false
        t.references :user, foreign_key: { on_delete: :nullify }
        t.string :respondent_name
        # MySQL does not support a literal JSON default on all versions.
        # SatisfactionFormsController#submit always supplies the answers hash.
        t.json :answers, null: false
        t.timestamps
      end
    end
    unless index_exists?(:satisfaction_survey_responses, [:satisfaction_survey_period_id, :user_id], unique: true, name: "idx_satisfaction_response_once")
      add_index :satisfaction_survey_responses, [:satisfaction_survey_period_id, :user_id], unique: true, name: "idx_satisfaction_response_once"
    end
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "This migration preserves survey history; export new survey responses before any manual rollback."
  end
end
