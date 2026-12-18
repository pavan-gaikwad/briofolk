# @impl PROJECT_WORK.templates
# @impl PROJECT_WORK.hierarchy
# @impl PROJECT_WORK.structure
# @impl PROJECT_WORK.history
class CreateProjectWork < ActiveRecord::Migration[8.1]
  def change
    create_table :templates do |t|
      t.references :studio, foreign_key: true
      t.string :key, null: false
      t.string :name, null: false
      t.string :category, null: false
      t.text :description
      t.jsonb :structure, null: false, default: {}
      t.timestamps
    end
    add_index :templates, :key, unique: true, where: "studio_id IS NULL"
    add_index :templates, [ :studio_id, :key ], unique: true

    create_table :projects do |t|
      t.references :studio, null: false, foreign_key: true
      t.references :template, foreign_key: true
      t.bigint :parent_id
      t.string :title, null: false
      t.text :mission
      t.string :status, null: false, default: "draft"
      t.date :target_on
      t.jsonb :done_when, null: false, default: []
      t.integer :lock_version, null: false, default: 0
      t.timestamps
    end
    add_index :projects, [ :id, :studio_id ], unique: true
    add_index :projects, :parent_id
    add_foreign_key :projects, :projects, column: [ :parent_id, :studio_id ], primary_key: [ :id, :studio_id ]
    add_check_constraint :projects, "parent_id IS NULL OR parent_id <> id", name: "projects_not_self_parent"
    add_check_constraint :projects, "status IN ('draft','active','on_hold','complete','archived')", name: "projects_valid_status"

    create_table :phases do |t|
      t.references :project, null: false, foreign_key: true
      t.string :title, null: false
      t.string :status, null: false, default: "not_started"
      t.integer :position, null: false, default: 0
      t.date :starts_on
      t.date :target_on
      t.integer :lock_version, null: false, default: 0
      t.timestamps
    end
    add_index :phases, [ :id, :project_id ], unique: true
    add_check_constraint :phases, "status IN ('not_started','active','waiting','complete')", name: "phases_valid_status"
    add_check_constraint :phases, "target_on IS NULL OR starts_on IS NULL OR target_on >= starts_on", name: "phases_date_order"

    [ :milestones, :deliverables ].each do |table|
      create_table table do |t|
        t.references :project, null: false, foreign_key: true
        t.bigint :phase_id
        t.string :title, null: false
        t.date :target_on
        t.date :actual_on if table == :milestones
        t.string :status, null: false, default: "requested" if table == :deliverables
        t.integer :lock_version, null: false, default: 0
        t.timestamps
      end
      add_foreign_key table, :phases, column: [ :phase_id, :project_id ], primary_key: [ :id, :project_id ]
      add_index table, :phase_id
    end

    create_table :plan_changes do |t|
      t.references :project, null: false, foreign_key: true
      t.references :subject, polymorphic: true, null: false
      t.references :user, null: false, foreign_key: true
      t.string :field, null: false
      t.date :from_date
      t.date :to_date
      t.datetime :created_at, null: false
    end
  end
end
