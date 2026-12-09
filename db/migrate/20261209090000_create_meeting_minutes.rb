class CreateMeetingMinutes < ActiveRecord::Migration[7.0]
  def change
    create_table :meeting_minutes do |t|
      t.date :meeting_date
      t.string :title
      t.text :participants
      t.references :created_by, null: true,
                   foreign_key: { to_table: :users, on_delete: :nullify }
      t.timestamps
    end

    add_index :meeting_minutes, :meeting_date
  end
end
