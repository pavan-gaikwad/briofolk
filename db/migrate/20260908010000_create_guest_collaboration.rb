# @impl GUEST_COLLABORATION.engagements
# @impl GUEST_COLLABORATION.access
# @impl GUEST_COLLABORATION.sharing
# @impl GUEST_COLLABORATION.review
# @impl GUEST_COLLABORATION.conversations
class CreateGuestCollaboration < ActiveRecord::Migration[8.1]
  def change
    create_table :engagements do |t|
      t.references :project, null: false, foreign_key: true
      t.references :person, null: false, foreign_key: true
      t.references :phase, foreign_key: true
      t.string :role, null: false
      t.string :kind, null: false, default: "collaborator"
      t.text :brief, :terms, :session_details
      t.date :starts_on, :ends_on
      t.decimal :agreed_amount, precision: 12, scale: 2
      t.string :currency, null: false, default: "INR"
      t.datetime :access_until, null: false
      t.datetime :closed_at, :invite_expires_at, :accepted_at
      t.string :token_digest
      t.timestamps
    end
    add_index :engagements, :token_digest, unique: true
    create_table :guest_sessions do |t|
      t.references :engagement, null: false, foreign_key: true
      t.datetime :expires_at, null: false
      t.timestamps
    end
    create_table :deliverable_shares do |t|
      t.references :engagement, null: false, foreign_key: true
      t.references :deliverable, null: false, foreign_key: true
      t.timestamps
    end
    add_index :deliverable_shares, [ :engagement_id, :deliverable_id ], unique: true
    create_table :conversations do |t|
      t.references :project, null: false, foreign_key: true
      t.references :engagement, foreign_key: true
      t.string :title, null: false
      t.timestamps
    end
    add_index :conversations, :engagement_id, unique: true, name: "one_conversation_per_engagement", where: "engagement_id IS NOT NULL"
    create_table :messages do |t|
      t.references :conversation, null: false, foreign_key: true
      t.references :user, foreign_key: true
      t.references :engagement, foreign_key: true
      t.text :body
      t.timestamps
    end
    create_table :submissions do |t|
      t.references :deliverable, null: false, foreign_key: true
      t.references :user, foreign_key: true
      t.references :engagement, foreign_key: true
      t.text :body
      t.timestamps
    end
    create_table :reviews do |t|
      t.references :submission, null: false, foreign_key: true, index: { unique: true }
      t.references :user, foreign_key: true
      t.references :engagement, foreign_key: true
      t.string :outcome, null: false
      t.text :body
      t.timestamps
    end
    create_table :decisions do |t|
      t.references :project, null: false, foreign_key: true
      t.references :user, foreign_key: true
      t.references :engagement, foreign_key: true
      t.references :source, polymorphic: true, null: false
      t.string :statement, null: false, limit: 500
      t.timestamps
    end
    add_index :decisions, [ :source_type, :source_id ], unique: true
    create_table :artifacts do |t|
      t.references :owner, polymorphic: true, null: false
      t.string :url, limit: 2000
      t.timestamps
    end
  end
end
