class CreateMentions < ActiveRecord::Migration[8.1]
  def change
    create_table :mentions do |t|
      t.references :source, polymorphic: true, null: false
      t.references :person, null: false, foreign_key: true
      t.string :field, null: false
      t.integer :start, null: false
      t.integer :finish, null: false
      t.string :text, null: false
      t.timestamps
    end
    add_index :mentions, [ :source_type, :source_id, :field, :start ], unique: true
  end
end
