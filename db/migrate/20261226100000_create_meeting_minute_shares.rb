class CreateMeetingMinuteShares < ActiveRecord::Migration[7.0]
  def change
    # Existing minutes deliberately receive no shares: only their creator
    # retains access until they choose recipients. No meeting data is changed.
    create_table :meeting_minute_shares do |t|
      t.references :meeting_minute, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.datetime :read_at
      t.timestamps
    end

    add_index :meeting_minute_shares, [:meeting_minute_id, :user_id], unique: true,
              name: "idx_meeting_minute_shares_recipient"
  end
end
