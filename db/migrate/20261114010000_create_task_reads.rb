class CreateTaskReads < ActiveRecord::Migration[8.1]
  def change
    create_table :task_reads do |t|
      t.references :user, null: false, foreign_key: true, index: false
      t.references :task, null: false, foreign_key: true
      t.datetime :last_read_at, null: false
    end
    add_index :task_reads, [ :user_id, :task_id ], unique: true
  end
end
