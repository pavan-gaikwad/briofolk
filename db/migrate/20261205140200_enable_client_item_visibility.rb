class EnableClientItemVisibility < ActiveRecord::Migration[8.1]
  def change
    add_column :studios, :client_item_visibility_enabled, :boolean, default: false, null: false
    add_column :tasks, :visible_to_clients, :boolean, default: false, null: false
    add_column :artifacts, :visible_to_clients, :boolean, default: false, null: false
    add_index :tasks, :project_id, where: "visible_to_clients", name: "index_shared_tasks_on_project"
    add_index :artifacts, [ :owner_type, :owner_id ], where: "visible_to_clients", name: "index_shared_artifacts_on_owner"
    change_column_null :comments, :user_id, true
    add_reference :comments, :engagement, foreign_key: true
    add_check_constraint :comments, "(user_id IS NOT NULL) <> (engagement_id IS NOT NULL)", name: "comments_exactly_one_author"
  end
end
