class AddTaskDescriptions < ActiveRecord::Migration[8.1]
  def change
    add_column :tasks, :description, :text, null: false, default: ""
  end
end
