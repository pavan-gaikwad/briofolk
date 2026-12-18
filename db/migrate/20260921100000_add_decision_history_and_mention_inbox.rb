class AddDecisionHistoryAndMentionInbox < ActiveRecord::Migration[8.1]
  def change
    change_column_null :decisions, :source_id, true
    change_column_null :decisions, :source_type, true
    add_column :decisions, :status, :string, null: false, default: "active"
    add_column :decisions, :lock_version, :integer, null: false, default: 0
    add_reference :decisions, :superseded_by, foreign_key: { to_table: :decisions }
    create_table :decision_changes do |t|
      t.references :decision, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.string :action, null: false
      t.text :previous_statement, null: false
      t.text :statement, null: false
      t.text :body, null: false
      t.timestamps
    end
    add_column :notifications, :mention, :boolean, null: false, default: false
    reversible do |dir|
      dir.up { execute "UPDATE notifications SET mention = TRUE WHERE source_type = 'Message' AND label = 'Mentioned you'" }
    end
  end
end
