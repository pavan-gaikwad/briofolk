class AddStudioWorkAgreementsAndIdentities < ActiveRecord::Migration[8.1]
  def up
    add_column :projects, :budget_amount, :decimal, precision: 12, scale: 2
    add_check_constraint :projects, "budget_amount >= 0", name: "project_budget_nonnegative"
    add_reference :engagements, :studio, foreign_key: true
    execute "UPDATE engagements SET studio_id = projects.studio_id FROM projects WHERE projects.id = engagements.project_id"
    change_column_null :engagements, :studio_id, false
    add_column :engagements, :allocation_mode, :string, null: false, default: "equal"
    add_column :engagements, :lock_version, :integer, null: false, default: 0
    create_table :engagement_projects do |t|
      t.references :engagement, null: false, foreign_key: true
      t.references :project, null: false, foreign_key: true
      t.decimal :allocated_amount, precision: 12, scale: 2
      t.timestamps
    end
    add_index :engagement_projects, [ :engagement_id, :project_id ], unique: true
    add_check_constraint :engagement_projects, "allocated_amount >= 0", name: "engagement_allocation_nonnegative"
    execute "INSERT INTO engagement_projects (engagement_id, project_id, created_at, updated_at) SELECT id, project_id, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP FROM engagements"
    add_column :memberships, :display_name, :string
    create_table :email_identities do |t|
      t.references :owner, polymorphic: true, null: false, index: { unique: true }
      t.references :requested_by, null: false, foreign_key: { to_table: :users }
      t.string :address, null: false
      t.datetime :verified_at
      t.string :token_digest
      t.datetime :expires_at
      t.timestamps
    end
    add_index :email_identities, :token_digest, unique: true
  end

  def down
    drop_table :email_identities
    remove_column :memberships, :display_name
    drop_table :engagement_projects
    remove_column :engagements, :lock_version
    remove_column :engagements, :allocation_mode
    remove_reference :engagements, :studio, foreign_key: true
    remove_check_constraint :projects, name: "project_budget_nonnegative"
    remove_column :projects, :budget_amount
  end
end
