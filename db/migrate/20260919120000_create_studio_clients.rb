class CreateStudioClients < ActiveRecord::Migration[8.1]
  def change
    create_table :clients do |t|
      t.references :studio, null: false, foreign_key: true
      t.string :name, null: false, limit: 100
      t.text :notes
      t.datetime :archived_at
      t.timestamps
    end

    add_index :clients, "studio_id, lower(name)", unique: true, name: "index_clients_on_studio_id_and_normalized_name"
    add_check_constraint :clients, "char_length(btrim(name)) BETWEEN 1 AND 100", name: "clients_valid_name"
    add_check_constraint :clients, "notes IS NULL OR char_length(notes) <= 4000", name: "clients_notes_length"

    add_reference :people, :client, null: true, foreign_key: true
    add_column :people, :phone, :string, limit: 40
    add_column :people, :notes, :text
    add_check_constraint :people, "notes IS NULL OR char_length(notes) <= 4000", name: "people_notes_length"

    add_reference :projects, :client, null: true, foreign_key: true
  end
end
