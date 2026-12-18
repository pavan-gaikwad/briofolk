# @impl STUDIO_FOUNDATION.shell
class CreateProjectPreferences < ActiveRecord::Migration[8.0]
  def change
    create_table :project_preferences do |t|
      t.references :user, null: false, foreign_key: true
      t.references :project, null: false, foreign_key: true
      t.boolean :favorited, default: false, null: false
      t.datetime :last_accessed_at
    end
    add_index :project_preferences, [ :user_id, :project_id ], unique: true
  end
end
