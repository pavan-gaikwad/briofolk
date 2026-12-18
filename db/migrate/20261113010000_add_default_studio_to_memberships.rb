# @impl STUDIO_FOUNDATION.sessions
class AddDefaultStudioToMemberships < ActiveRecord::Migration[8.0]
  def change
    add_column :memberships, :default_studio, :boolean, null: false, default: false
    add_index :memberships, :user_id, unique: true, where: "default_studio = true",
      name: "index_memberships_on_user_id_default_studio"
  end
end
