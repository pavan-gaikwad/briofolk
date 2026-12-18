# @impl MONEY_TRACKING.currency
# @impl MONEY_TRACKING.lines
# @impl MONEY_TRACKING.settlements
class CreateMoneyTracking < ActiveRecord::Migration[8.1]
  def up
    add_column :studios, :currency, :string, null: false, default: "INR"
    select_all("SELECT projects.studio_id, array_agg(DISTINCT engagements.currency) AS currencies FROM engagements JOIN projects ON projects.id = engagements.project_id WHERE agreed_amount IS NOT NULL GROUP BY projects.studio_id").each do |row|
      currencies = row["currencies"].is_a?(Array) ? row["currencies"] : row["currencies"].delete("{}").split(",")
      raise "Resolve mixed or unsupported engagement currencies before migrating" unless currencies.size == 1 && %w[INR USD EUR GBP AUD CAD SGD AED].include?(currencies.first)
      execute "UPDATE studios SET currency = #{quote(currencies.first)} WHERE id = #{quote(row['studio_id'])}"
    end
    execute "UPDATE engagements SET currency = studios.currency FROM projects JOIN studios ON studios.id = projects.studio_id WHERE engagements.project_id = projects.id AND engagements.agreed_amount IS NULL"
    create_table :money_entries do |t|
      t.references :project, null: false, foreign_key: true
      t.references :engagement, foreign_key: true, index: { unique: true }
      t.references :phase, foreign_key: true
      t.references :person, foreign_key: true
      t.string :title, null: false
      t.string :direction, null: false, default: "cost"
      t.decimal :planned_amount, :committed_amount, precision: 12, scale: 2
      t.date :due_on
      t.integer :lock_version, null: false, default: 0
      t.timestamps
    end
    create_table :settlements do |t|
      t.references :money_entry, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.decimal :amount, precision: 12, scale: 2, null: false
      t.date :occurred_on, null: false
      t.string :reference
      t.string :request_key, null: false
      t.datetime :reversed_at
      t.references :reversed_by, foreign_key: { to_table: :users }
      t.string :reversal_reason, limit: 500
      t.timestamps
    end
    add_index :settlements, [ :money_entry_id, :request_key ], unique: true
    add_check_constraint :settlements, "amount > 0", name: "settlements_positive"
    create_table :money_changes do |t|
      t.references :money_entry, null: false, foreign_key: true
      t.references :user, foreign_key: true
      t.jsonb :details, null: false, default: {}
      t.string :note, limit: 500
      t.datetime :created_at, null: false
    end
    execute "INSERT INTO money_entries (project_id, engagement_id, phase_id, person_id, title, direction, created_at, updated_at) SELECT project_id, id, phase_id, person_id, role, 'cost', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP FROM engagements"
    execute "INSERT INTO money_changes (money_entry_id, details, note, created_at) SELECT money_entries.id, jsonb_build_object('agreed_amount', jsonb_build_array(NULL, engagements.agreed_amount::text)), 'Initial agreement', CURRENT_TIMESTAMP FROM money_entries JOIN engagements ON engagements.id = money_entries.engagement_id"
  end

  def down
    drop_table :money_changes
    drop_table :settlements
    drop_table :money_entries
    remove_column :studios, :currency
  end
end
