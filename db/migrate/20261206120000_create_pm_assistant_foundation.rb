class CreatePmAssistantFoundation < ActiveRecord::Migration[8.1]
  def change
    add_column :studios, :pm_assistant_enabled, :boolean, default: false, null: false

    create_table :pm_assistant_threads do |t|
      t.string :public_id, null: false, index: { unique: true }
      t.references :studio, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.references :project, foreign_key: true
      t.string :title, limit: 140
      t.jsonb :display_messages, default: [], null: false
      t.jsonb :protocol_messages, default: [], null: false
      t.jsonb :pending_confirmation
      t.datetime :last_active_at, null: false
      t.timestamps
      t.index %i[studio_id user_id last_active_at]
    end

    create_table :pm_assistant_runs do |t|
      t.references :studio, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.references :pm_assistant_thread, null: false, foreign_key: true
      t.string :model
      t.string :status, default: "running", null: false
      %i[input_tokens cached_input_tokens output_tokens tool_calls_count requests_count].each do |column|
        t.integer column, default: 0, null: false
      end
      t.integer :duration_ms
      t.timestamps
      t.index %i[studio_id created_at]
      t.check_constraint "status IN ('running','completed','confirmed','failed','rate_limited','cancelled')", name: "pm_assistant_run_status"
    end
  end
end
