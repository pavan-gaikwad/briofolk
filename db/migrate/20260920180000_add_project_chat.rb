class AddProjectChat < ActiveRecord::Migration[8.1]
  def change
    add_column :conversations, :project_chat, :boolean, null: false, default: false
    add_index :conversations, :project_id, unique: true, where: "project_chat = true", name: "one_group_chat_per_project"
    add_check_constraint :conversations, "NOT project_chat OR engagement_id IS NULL", name: "project_chat_has_no_private_engagement"
    add_column :messages, :mentions, :jsonb, null: false, default: []
  end
end
