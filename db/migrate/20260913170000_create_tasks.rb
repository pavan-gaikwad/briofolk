class CreateTasks < ActiveRecord::Migration[8.1]
  def change
    create_table :tasks do |t|
      t.references :project, null: false, foreign_key: true
      t.references :phase, foreign_key: true
      t.string :title, null: false
      t.string :status, null: false, default: "todo"
      t.integer :position, null: false, default: 0
      t.integer :lock_version, null: false, default: 0
      t.date :target_on
      t.timestamps
    end
    add_index :tasks, [ :project_id, :phase_id, :position ]
    add_check_constraint :tasks, "position >= 0", name: "tasks_position_nonnegative"
  end
end
