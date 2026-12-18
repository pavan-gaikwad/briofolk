# @impl REUSABLE_WORK.context
# @impl REUSABLE_WORK.library
class AddReusableWork < ActiveRecord::Migration[8.1]
  def change
    add_column :templates, :lock_version, :integer, null: false, default: 0
    add_column :projects, :context, :jsonb, null: false, default: {}
    add_column :projects, :tags, :jsonb, null: false, default: []
    add_column :projects, :release_managed_by_parent, :boolean, null: false, default: false
  end
end
