class CreateComments < ActiveRecord::Migration[8.1]
  def change
    create_table :comments do |t|
      t.references :project, null: false, foreign_key: true
      t.references :commentable, polymorphic: true, null: false
      t.references :user, null: false, foreign_key: true
      t.text :body, null: false
      t.timestamps
    end
    add_index :comments, [ :project_id, :created_at, :id ]
    add_check_constraint :comments, "commentable_type IN ('Task', 'Artifact')", name: "comments_supported_subject"
  end
end
