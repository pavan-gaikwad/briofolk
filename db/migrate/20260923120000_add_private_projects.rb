# @impl PRIVATE_PROJECTS.create
class AddPrivateProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :visibility, :string, null: false, default: "studio"
    add_check_constraint :projects, "visibility IN ('studio', 'private')", name: "projects_valid_visibility"
    create_table :project_memberships do |t|
      t.references :project, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.timestamps
    end
    add_index :project_memberships, [ :project_id, :user_id ], unique: true
  end
end
