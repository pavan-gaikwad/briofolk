# @impl REPEAT_COLLABORATION.team
# @impl REPEAT_COLLABORATION.return
# @impl REPEAT_COLLABORATION.notifications
class AddRepeatCollaboration < ActiveRecord::Migration[8.1]
  def change
    add_column :memberships, :role, :string, null: false, default: "member"
    add_column :memberships, :email_notifications, :boolean, null: false, default: true
    add_column :engagements, :email_notifications, :boolean, null: false, default: true
    reversible do |dir|
      dir.up do
        execute <<~SQL
          UPDATE memberships SET role = 'owner' WHERE id IN (
            SELECT DISTINCT ON (studio_id) id FROM memberships ORDER BY studio_id, created_at, id
          )
        SQL
      end
    end
    add_check_constraint :memberships, "role IN ('owner', 'member')", name: "membership_role"
    add_index :memberships, :studio_id, unique: true, where: "role = 'owner'", name: "one_studio_owner"
    create_table :guest_return_links do |t|
      t.references :engagement, null: false, foreign_key: true
      t.string :token_digest, null: false
      t.datetime :expires_at, null: false
      t.timestamps
    end
    add_index :guest_return_links, :token_digest, unique: true
    create_table :notifications do |t|
      t.references :studio, null: false, foreign_key: true
      t.references :user, foreign_key: true
      t.references :engagement, foreign_key: true
      t.references :source, polymorphic: true, null: false
      t.string :event_key, null: false
      t.string :label, null: false
      t.datetime :read_at
      t.datetime :delivered_at
      t.datetime :suppressed_at
      t.datetime :retry_at, null: false, default: -> { 'CURRENT_TIMESTAMP' }
      t.integer :attempts, null: false, default: 0
      t.timestamps
    end
    add_check_constraint :notifications, "(user_id IS NULL) <> (engagement_id IS NULL)", name: "notification_recipient"
    add_index :notifications, [ :event_key, :user_id ], unique: true, where: "user_id IS NOT NULL"
    add_index :notifications, [ :event_key, :engagement_id ], unique: true, where: "engagement_id IS NOT NULL"
    add_index :notifications, :retry_at, where: "delivered_at IS NULL AND suppressed_at IS NULL", name: "pending_notification_email"
  end
end
