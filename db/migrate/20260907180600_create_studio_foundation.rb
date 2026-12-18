# @impl STUDIO_FOUNDATION.signup
# @impl STUDIO_FOUNDATION.isolation
# @impl STUDIO_FOUNDATION.invites
class CreateStudioFoundation < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :name, :string, null: false
    add_check_constraint :users, "email_address = lower(btrim(email_address))", name: "users_normalized_email"

    create_table :studios do |t|
      t.string :name, null: false
      t.timestamps
    end
    add_check_constraint :studios, "char_length(btrim(name)) BETWEEN 1 AND 100", name: "studios_valid_name"

    create_table :memberships do |t|
      t.references :studio, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.timestamps
    end
    add_index :memberships, [ :studio_id, :user_id ], unique: true

    create_table :people do |t|
      t.references :studio, null: false, foreign_key: true
      t.references :user, foreign_key: true
      t.string :name, null: false
      t.string :email_address, null: false
      t.timestamps
    end
    add_index :people, [ :studio_id, :user_id ], unique: true
    add_index :people, [ :studio_id, :email_address ], unique: true

    create_table :invitations do |t|
      t.references :studio, null: false, foreign_key: true
      t.string :email_address, null: false
      t.string :token_digest, null: false
      t.datetime :expires_at, null: false
      t.datetime :accepted_at
      t.datetime :revoked_at
      t.timestamps
    end
    add_index :invitations, :token_digest, unique: true
    add_index :invitations, [ :studio_id, :email_address ], unique: true
  end
end
