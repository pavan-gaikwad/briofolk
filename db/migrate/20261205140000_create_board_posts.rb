class CreateBoardPosts < ActiveRecord::Migration[8.1]
  def change
    create_table :board_posts do |t|
      t.references :project, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.string :public_id, null: false, index: { unique: true }
      t.string :title, null: false
      t.text :body, null: false
      t.string :category, null: false, default: "update"
      t.datetime :pinned_at
      t.boolean :visible_to_clients, null: false, default: false
      t.integer :lock_version, null: false, default: 0
      t.timestamps
      t.index [ :project_id, :pinned_at, :updated_at ]
    end
  end
end
