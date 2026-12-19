class CreateMemberDocuments < ActiveRecord::Migration[7.0]
  def change
    add_column :users, :personnel_address, :text
    create_table :member_documents do |t|
      t.references :user, null: false, foreign_key: true
      t.string :category, null: false
      t.boolean :not_applicable, null: false, default: false
      t.timestamps
    end
    add_index :member_documents, %i[user_id category], unique: true
  end
end
