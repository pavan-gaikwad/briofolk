# @impl STUDIO_NOW.dependencies
# @impl STUDIO_NOW.impact
# @impl STUDIO_NOW.calendar
class AddStudioNow < ActiveRecord::Migration[8.1]
  def change
    add_column :studios, :time_zone, :string, null: false, default: "UTC"
    create_table :work_dependencies do |t|
      t.references :studio, null: false, foreign_key: true
      t.references :prerequisite, polymorphic: true, null: false
      t.references :dependent, polymorphic: true, null: false
      t.references :user, null: false, foreign_key: true
      t.string :explanation, limit: 500
      t.datetime :removed_at
      t.references :removed_by, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :work_dependencies, [ :prerequisite_type, :prerequisite_id, :dependent_type, :dependent_id ], unique: true, where: "removed_at IS NULL", name: "unique_active_work_dependency"
    add_check_constraint :work_dependencies, "prerequisite_type IN ('Phase','Milestone','Deliverable') AND dependent_type IN ('Phase','Milestone','Deliverable')", name: "work_dependency_types"
    create_table :impact_notes do |t|
      t.references :project, null: false, foreign_key: true
      t.references :subject, polymorphic: true, null: false
      t.references :user, null: false, foreign_key: true
      t.text :body, null: false
      t.timestamps
    end
  end
end
