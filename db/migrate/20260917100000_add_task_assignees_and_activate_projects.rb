class AddTaskAssigneesAndActivateProjects < ActiveRecord::Migration[8.1]
  def up
    add_reference :tasks, :assignee, foreign_key: { to_table: :people }
    change_column_default :projects, :status, from: "draft", to: "active"
    execute "UPDATE projects SET status = 'active' WHERE status = 'draft'"
    remove_check_constraint :projects, name: "projects_valid_status"
    add_check_constraint :projects, "status IN ('active','on_hold','complete','archived')", name: "projects_valid_status"
  end

  def down
    remove_check_constraint :projects, name: "projects_valid_status"
    add_check_constraint :projects, "status IN ('draft','active','on_hold','complete','archived')", name: "projects_valid_status"
    change_column_default :projects, :status, from: "active", to: "draft"
    remove_reference :tasks, :assignee, foreign_key: { to_table: :people }
  end
end
