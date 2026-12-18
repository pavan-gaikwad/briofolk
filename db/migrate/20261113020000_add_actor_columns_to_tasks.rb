# @impl PROJECT_WORK.structure
class AddActorColumnsToTasks < ActiveRecord::Migration[8.0]
  def change
    add_reference :tasks, :created_by, foreign_key: { to_table: :users }
    add_reference :tasks, :assigned_by, foreign_key: { to_table: :users }
  end
end
