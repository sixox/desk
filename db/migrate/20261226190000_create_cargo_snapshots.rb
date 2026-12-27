class CreateCargoSnapshots < ActiveRecord::Migration[7.0]
  def change
    create_table :cargo_snapshots do |t|
      t.string :filename, null: false
      t.string :checksum, null: false, limit: 64
      t.text :payload, null: false, limit: 16_777_215
      t.references :uploaded_by, null: true, foreign_key: { to_table: :users, on_delete: :nullify }
      t.timestamps
    end
  end
end
