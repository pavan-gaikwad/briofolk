# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_06_120100) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "artifacts", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "owner_id", null: false
    t.string "owner_type", null: false
    t.string "public_id", null: false
    t.datetime "updated_at", null: false
    t.string "url", limit: 2000
    t.boolean "visible_to_clients", default: false, null: false
    t.index ["owner_type", "owner_id"], name: "index_artifacts_on_owner"
    t.index ["owner_type", "owner_id"], name: "index_shared_artifacts_on_owner", where: "visible_to_clients"
    t.index ["public_id"], name: "index_artifacts_on_public_id", unique: true
  end

  create_table "board_posts", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.bigint "user_id", null: false
    t.string "public_id", null: false
    t.string "title", null: false
    t.text "body", null: false
    t.string "category", default: "update", null: false
    t.datetime "pinned_at"
    t.boolean "visible_to_clients", default: false, null: false
    t.integer "lock_version", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id", "pinned_at", "updated_at"], name: "index_board_posts_on_project_id_and_pinned_at_and_updated_at"
    t.index ["project_id"], name: "index_board_posts_on_project_id"
    t.index ["public_id"], name: "index_board_posts_on_public_id", unique: true
    t.index ["user_id"], name: "index_board_posts_on_user_id"
  end

  create_table "clients", force: :cascade do |t|
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.string "name", limit: 100, null: false
    t.text "notes"
    t.string "public_id", null: false
    t.bigint "studio_id", null: false
    t.datetime "updated_at", null: false
    t.index "studio_id, lower((name)::text)", name: "index_clients_on_studio_id_and_normalized_name", unique: true
    t.index ["public_id"], name: "index_clients_on_public_id", unique: true
    t.index ["studio_id"], name: "index_clients_on_studio_id"
    t.check_constraint "char_length(btrim(name::text)) >= 1 AND char_length(btrim(name::text)) <= 100", name: "clients_valid_name"
    t.check_constraint "notes IS NULL OR char_length(notes) <= 4000", name: "clients_notes_length"
  end

  create_table "comments", force: :cascade do |t|
    t.text "body", null: false
    t.bigint "commentable_id", null: false
    t.string "commentable_type", null: false
    t.datetime "created_at", null: false
    t.bigint "project_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.bigint "engagement_id"
    t.index ["commentable_type", "commentable_id"], name: "index_comments_on_commentable"
    t.index ["engagement_id"], name: "index_comments_on_engagement_id"
    t.index ["project_id", "created_at", "id"], name: "index_comments_on_project_id_and_created_at_and_id"
    t.index ["project_id"], name: "index_comments_on_project_id"
    t.index ["user_id"], name: "index_comments_on_user_id"
    t.check_constraint "(user_id IS NOT NULL) <> (engagement_id IS NOT NULL)", name: "comments_exactly_one_author"
    t.check_constraint "commentable_type::text = ANY (ARRAY['Task'::character varying, 'Artifact'::character varying, 'Decision'::character varying, 'BoardPost'::character varying]::text[])", name: "comments_supported_subject"
  end

  create_table "conversations", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "engagement_id"
    t.boolean "project_chat", default: false, null: false
    t.bigint "project_id", null: false
    t.string "public_id", null: false
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.index ["engagement_id"], name: "index_conversations_on_engagement_id"
    t.index ["engagement_id"], name: "one_conversation_per_engagement", unique: true, where: "(engagement_id IS NOT NULL)"
    t.index ["project_id"], name: "index_conversations_on_project_id"
    t.index ["project_id"], name: "one_group_chat_per_project", unique: true, where: "(project_chat = true)"
    t.index ["public_id"], name: "index_conversations_on_public_id", unique: true
    t.check_constraint "NOT project_chat OR engagement_id IS NULL", name: "project_chat_has_no_private_engagement"
  end

  create_table "decision_changes", force: :cascade do |t|
    t.string "action", null: false
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.bigint "decision_id", null: false
    t.text "previous_statement", null: false
    t.text "statement", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["decision_id"], name: "index_decision_changes_on_decision_id"
    t.index ["user_id"], name: "index_decision_changes_on_user_id"
  end

  create_table "decisions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "engagement_id"
    t.integer "lock_version", default: 0, null: false
    t.bigint "project_id", null: false
    t.string "public_id", null: false
    t.bigint "source_id"
    t.string "source_type"
    t.string "statement", limit: 500, null: false
    t.string "status", default: "active", null: false
    t.bigint "superseded_by_id"
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.index ["engagement_id"], name: "index_decisions_on_engagement_id"
    t.index ["project_id"], name: "index_decisions_on_project_id"
    t.index ["public_id"], name: "index_decisions_on_public_id", unique: true
    t.index ["source_type", "source_id"], name: "index_decisions_on_source"
    t.index ["source_type", "source_id"], name: "index_decisions_on_source_type_and_source_id", unique: true
    t.index ["superseded_by_id"], name: "index_decisions_on_superseded_by_id"
    t.index ["user_id"], name: "index_decisions_on_user_id"
  end

  create_table "deliverable_shares", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "deliverable_id", null: false
    t.bigint "engagement_id", null: false
    t.datetime "updated_at", null: false
    t.index ["deliverable_id"], name: "index_deliverable_shares_on_deliverable_id"
    t.index ["engagement_id", "deliverable_id"], name: "index_deliverable_shares_on_engagement_id_and_deliverable_id", unique: true
    t.index ["engagement_id"], name: "index_deliverable_shares_on_engagement_id"
  end

  create_table "deliverables", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "lock_version", default: 0, null: false
    t.bigint "phase_id"
    t.bigint "project_id", null: false
    t.string "public_id", null: false
    t.string "status", default: "requested", null: false
    t.date "target_on"
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.index ["phase_id"], name: "index_deliverables_on_phase_id"
    t.index ["project_id"], name: "index_deliverables_on_project_id"
    t.index ["public_id"], name: "index_deliverables_on_public_id", unique: true
  end

  create_table "email_identities", force: :cascade do |t|
    t.string "address", null: false
    t.datetime "created_at", null: false
    t.datetime "expires_at"
    t.bigint "owner_id", null: false
    t.string "owner_type", null: false
    t.bigint "requested_by_id", null: false
    t.string "token_digest"
    t.datetime "updated_at", null: false
    t.datetime "verified_at"
    t.index ["owner_type", "owner_id"], name: "index_email_identities_on_owner", unique: true
    t.index ["requested_by_id"], name: "index_email_identities_on_requested_by_id"
    t.index ["token_digest"], name: "index_email_identities_on_token_digest", unique: true
  end

  create_table "engagement_projects", force: :cascade do |t|
    t.decimal "allocated_amount", precision: 12, scale: 2
    t.datetime "created_at", null: false
    t.bigint "engagement_id", null: false
    t.bigint "project_id", null: false
    t.datetime "updated_at", null: false
    t.index ["engagement_id", "project_id"], name: "index_engagement_projects_on_engagement_id_and_project_id", unique: true
    t.index ["engagement_id"], name: "index_engagement_projects_on_engagement_id"
    t.index ["project_id"], name: "index_engagement_projects_on_project_id"
    t.check_constraint "allocated_amount >= 0::numeric", name: "engagement_allocation_nonnegative"
  end

  create_table "engagements", force: :cascade do |t|
    t.datetime "accepted_at"
    t.datetime "access_until", null: false
    t.decimal "agreed_amount", precision: 12, scale: 2
    t.string "allocation_mode", default: "equal", null: false
    t.text "brief"
    t.datetime "closed_at"
    t.datetime "created_at", null: false
    t.string "currency", default: "USD", null: false
    t.boolean "email_notifications", default: true, null: false
    t.date "ends_on"
    t.datetime "invite_expires_at"
    t.string "kind", default: "collaborator", null: false
    t.integer "lock_version", default: 0, null: false
    t.bigint "person_id", null: false
    t.bigint "phase_id"
    t.bigint "project_id", null: false
    t.string "public_id", null: false
    t.string "role", null: false
    t.text "session_details"
    t.date "starts_on"
    t.bigint "studio_id", null: false
    t.text "terms"
    t.string "token_digest"
    t.datetime "updated_at", null: false
    t.index ["person_id"], name: "index_engagements_on_person_id"
    t.index ["phase_id"], name: "index_engagements_on_phase_id"
    t.index ["project_id"], name: "index_engagements_on_project_id"
    t.index ["public_id"], name: "index_engagements_on_public_id", unique: true
    t.index ["studio_id"], name: "index_engagements_on_studio_id"
    t.index ["token_digest"], name: "index_engagements_on_token_digest", unique: true
  end

  create_table "guest_return_links", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "engagement_id", null: false
    t.datetime "expires_at", null: false
    t.string "token_digest", null: false
    t.datetime "updated_at", null: false
    t.index ["engagement_id"], name: "index_guest_return_links_on_engagement_id"
    t.index ["token_digest"], name: "index_guest_return_links_on_token_digest", unique: true
  end

  create_table "guest_sessions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "engagement_id", null: false
    t.datetime "expires_at", null: false
    t.datetime "updated_at", null: false
    t.index ["engagement_id"], name: "index_guest_sessions_on_engagement_id"
  end

  create_table "impact_notes", force: :cascade do |t|
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.bigint "project_id", null: false
    t.bigint "subject_id", null: false
    t.string "subject_type", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["project_id"], name: "index_impact_notes_on_project_id"
    t.index ["subject_type", "subject_id"], name: "index_impact_notes_on_subject"
    t.index ["user_id"], name: "index_impact_notes_on_user_id"
  end

  create_table "invitations", force: :cascade do |t|
    t.datetime "accepted_at"
    t.datetime "created_at", null: false
    t.string "email_address", null: false
    t.datetime "expires_at", null: false
    t.string "public_id", null: false
    t.datetime "revoked_at"
    t.bigint "studio_id", null: false
    t.string "token_digest", null: false
    t.datetime "updated_at", null: false
    t.index ["public_id"], name: "index_invitations_on_public_id", unique: true
    t.index ["studio_id", "email_address"], name: "index_invitations_on_studio_id_and_email_address", unique: true
    t.index ["studio_id"], name: "index_invitations_on_studio_id"
    t.index ["token_digest"], name: "index_invitations_on_token_digest", unique: true
  end

  create_table "memberships", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.boolean "default_studio", default: false, null: false
    t.string "display_name"
    t.boolean "email_notifications", default: true, null: false
    t.string "public_id", null: false
    t.string "role", default: "member", null: false
    t.bigint "studio_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["public_id"], name: "index_memberships_on_public_id", unique: true
    t.index ["studio_id", "user_id"], name: "index_memberships_on_studio_id_and_user_id", unique: true
    t.index ["studio_id"], name: "index_memberships_on_studio_id"
    t.index ["studio_id"], name: "one_studio_owner", unique: true, where: "((role)::text = 'owner'::text)"
    t.index ["user_id"], name: "index_memberships_on_user_id"
    t.index ["user_id"], name: "index_memberships_on_user_id_default_studio", unique: true, where: "(default_studio = true)"
    t.check_constraint "role::text = ANY (ARRAY['owner'::character varying::text, 'member'::character varying::text])", name: "membership_role"
  end

  create_table "mentions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "field", null: false
    t.integer "finish", null: false
    t.bigint "person_id", null: false
    t.bigint "source_id", null: false
    t.string "source_type", null: false
    t.integer "start", null: false
    t.string "text", null: false
    t.datetime "updated_at", null: false
    t.index ["person_id"], name: "index_mentions_on_person_id"
    t.index ["source_type", "source_id", "field", "start"], name: "idx_on_source_type_source_id_field_start_66b35e3de8", unique: true
    t.index ["source_type", "source_id"], name: "index_mentions_on_source"
  end

  create_table "messages", force: :cascade do |t|
    t.text "body"
    t.bigint "conversation_id", null: false
    t.datetime "created_at", null: false
    t.bigint "engagement_id"
    t.jsonb "mentions", default: [], null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.index ["conversation_id"], name: "index_messages_on_conversation_id"
    t.index ["engagement_id"], name: "index_messages_on_engagement_id"
    t.index ["user_id"], name: "index_messages_on_user_id"
  end

  create_table "milestones", force: :cascade do |t|
    t.date "actual_on"
    t.datetime "created_at", null: false
    t.integer "lock_version", default: 0, null: false
    t.bigint "phase_id"
    t.bigint "project_id", null: false
    t.string "public_id", null: false
    t.date "target_on"
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.index ["phase_id"], name: "index_milestones_on_phase_id"
    t.index ["project_id"], name: "index_milestones_on_project_id"
    t.index ["public_id"], name: "index_milestones_on_public_id", unique: true
  end

  create_table "money_changes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.jsonb "details", default: {}, null: false
    t.bigint "money_entry_id", null: false
    t.string "note", limit: 500
    t.bigint "user_id"
    t.index ["money_entry_id"], name: "index_money_changes_on_money_entry_id"
    t.index ["user_id"], name: "index_money_changes_on_user_id"
  end

  create_table "money_entries", force: :cascade do |t|
    t.decimal "committed_amount", precision: 12, scale: 2
    t.datetime "created_at", null: false
    t.string "direction", default: "cost", null: false
    t.date "due_on"
    t.bigint "engagement_id"
    t.integer "lock_version", default: 0, null: false
    t.bigint "person_id"
    t.bigint "phase_id"
    t.decimal "planned_amount", precision: 12, scale: 2
    t.bigint "project_id", null: false
    t.string "public_id", null: false
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.index ["engagement_id"], name: "index_money_entries_on_engagement_id", unique: true
    t.index ["person_id"], name: "index_money_entries_on_person_id"
    t.index ["phase_id"], name: "index_money_entries_on_phase_id"
    t.index ["project_id"], name: "index_money_entries_on_project_id"
    t.index ["public_id"], name: "index_money_entries_on_public_id", unique: true
  end

  create_table "notifications", force: :cascade do |t|
    t.integer "attempts", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "delivered_at"
    t.bigint "engagement_id"
    t.string "event_key", null: false
    t.string "label", null: false
    t.boolean "mention", default: false, null: false
    t.string "public_id", null: false
    t.datetime "read_at"
    t.datetime "retry_at", default: -> { "CURRENT_TIMESTAMP" }, null: false
    t.bigint "source_id", null: false
    t.string "source_type", null: false
    t.bigint "studio_id", null: false
    t.datetime "suppressed_at"
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.index ["engagement_id"], name: "index_notifications_on_engagement_id"
    t.index ["event_key", "engagement_id"], name: "index_notifications_on_event_key_and_engagement_id", unique: true, where: "(engagement_id IS NOT NULL)"
    t.index ["event_key", "user_id"], name: "index_notifications_on_event_key_and_user_id", unique: true, where: "(user_id IS NOT NULL)"
    t.index ["public_id"], name: "index_notifications_on_public_id", unique: true
    t.index ["retry_at"], name: "pending_notification_email", where: "((delivered_at IS NULL) AND (suppressed_at IS NULL))"
    t.index ["source_type", "source_id"], name: "index_notifications_on_source"
    t.index ["studio_id"], name: "index_notifications_on_studio_id"
    t.index ["user_id"], name: "index_notifications_on_user_id"
    t.check_constraint "(user_id IS NULL) <> (engagement_id IS NULL)", name: "notification_recipient"
  end

  create_table "people", force: :cascade do |t|
    t.bigint "client_id"
    t.datetime "created_at", null: false
    t.string "email_address", null: false
    t.string "name", null: false
    t.text "notes"
    t.string "phone", limit: 40
    t.string "public_id", null: false
    t.bigint "studio_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.index ["client_id"], name: "index_people_on_client_id"
    t.index ["public_id"], name: "index_people_on_public_id", unique: true
    t.index ["studio_id", "email_address"], name: "index_people_on_studio_id_and_email_address", unique: true
    t.index ["studio_id", "user_id"], name: "index_people_on_studio_id_and_user_id", unique: true
    t.index ["studio_id"], name: "index_people_on_studio_id"
    t.index ["user_id"], name: "index_people_on_user_id"
    t.check_constraint "notes IS NULL OR char_length(notes) <= 4000", name: "people_notes_length"
  end

  create_table "phases", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "lock_version", default: 0, null: false
    t.integer "position", default: 0, null: false
    t.bigint "project_id", null: false
    t.string "public_id", null: false
    t.date "starts_on"
    t.string "status", default: "not_started", null: false
    t.date "target_on"
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.index ["id", "project_id"], name: "index_phases_on_id_and_project_id", unique: true
    t.index ["project_id"], name: "index_phases_on_project_id"
    t.index ["public_id"], name: "index_phases_on_public_id", unique: true
    t.check_constraint "status::text = ANY (ARRAY['not_started'::character varying::text, 'active'::character varying::text, 'waiting'::character varying::text, 'complete'::character varying::text])", name: "phases_valid_status"
    t.check_constraint "target_on IS NULL OR starts_on IS NULL OR target_on >= starts_on", name: "phases_date_order"
  end

  create_table "plan_changes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "field", null: false
    t.date "from_date"
    t.bigint "project_id", null: false
    t.bigint "subject_id", null: false
    t.string "subject_type", null: false
    t.date "to_date"
    t.bigint "user_id", null: false
    t.index ["project_id"], name: "index_plan_changes_on_project_id"
    t.index ["subject_type", "subject_id"], name: "index_plan_changes_on_subject"
    t.index ["user_id"], name: "index_plan_changes_on_user_id"
  end

  create_table "pm_assistant_runs", force: :cascade do |t|
    t.bigint "studio_id", null: false
    t.bigint "user_id", null: false
    t.bigint "pm_assistant_thread_id"
    t.string "model"
    t.string "status", default: "running", null: false
    t.integer "input_tokens", default: 0, null: false
    t.integer "cached_input_tokens", default: 0, null: false
    t.integer "output_tokens", default: 0, null: false
    t.integer "tool_calls_count", default: 0, null: false
    t.integer "requests_count", default: 0, null: false
    t.integer "duration_ms"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["pm_assistant_thread_id"], name: "index_pm_assistant_runs_on_pm_assistant_thread_id"
    t.index ["studio_id", "created_at"], name: "index_pm_assistant_runs_on_studio_id_and_created_at"
    t.index ["studio_id"], name: "index_pm_assistant_runs_on_studio_id"
    t.index ["user_id"], name: "index_pm_assistant_runs_on_user_id"
    t.check_constraint "status::text = ANY (ARRAY['running'::character varying, 'completed'::character varying, 'confirmed'::character varying, 'failed'::character varying, 'rate_limited'::character varying, 'cancelled'::character varying]::text[])", name: "pm_assistant_run_status"
  end

  create_table "pm_assistant_threads", force: :cascade do |t|
    t.string "public_id", null: false
    t.bigint "studio_id", null: false
    t.bigint "user_id", null: false
    t.bigint "project_id"
    t.string "title", limit: 140
    t.jsonb "display_messages", default: [], null: false
    t.jsonb "protocol_messages", default: [], null: false
    t.jsonb "pending_confirmation"
    t.datetime "last_active_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id"], name: "index_pm_assistant_threads_on_project_id"
    t.index ["public_id"], name: "index_pm_assistant_threads_on_public_id", unique: true
    t.index ["studio_id", "user_id", "last_active_at"], name: "idx_on_studio_id_user_id_last_active_at_45535876c8"
    t.index ["studio_id"], name: "index_pm_assistant_threads_on_studio_id"
    t.index ["user_id"], name: "index_pm_assistant_threads_on_user_id"
  end

  create_table "project_memberships", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "project_id", null: false
    t.string "public_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["project_id", "user_id"], name: "index_project_memberships_on_project_id_and_user_id", unique: true
    t.index ["project_id"], name: "index_project_memberships_on_project_id"
    t.index ["public_id"], name: "index_project_memberships_on_public_id", unique: true
    t.index ["user_id"], name: "index_project_memberships_on_user_id"
  end

  create_table "project_preferences", force: :cascade do |t|
    t.boolean "favorited", default: false, null: false
    t.datetime "last_accessed_at"
    t.bigint "project_id", null: false
    t.bigint "user_id", null: false
    t.index ["project_id"], name: "index_project_preferences_on_project_id"
    t.index ["user_id", "project_id"], name: "index_project_preferences_on_user_id_and_project_id", unique: true
    t.index ["user_id"], name: "index_project_preferences_on_user_id"
  end

  create_table "projects", force: :cascade do |t|
    t.decimal "budget_amount", precision: 12, scale: 2
    t.bigint "client_id"
    t.jsonb "context", default: {}, null: false
    t.datetime "created_at", null: false
    t.jsonb "done_when", default: [], null: false
    t.integer "lock_version", default: 0, null: false
    t.text "mission"
    t.bigint "parent_id"
    t.string "public_id", null: false
    t.boolean "release_managed_by_parent", default: false, null: false
    t.string "status", default: "active", null: false
    t.bigint "studio_id", null: false
    t.jsonb "tags", default: [], null: false
    t.date "target_on"
    t.bigint "template_id"
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.string "visibility", default: "studio", null: false
    t.index ["client_id"], name: "index_projects_on_client_id"
    t.index ["id", "studio_id"], name: "index_projects_on_id_and_studio_id", unique: true
    t.index ["parent_id"], name: "index_projects_on_parent_id"
    t.index ["public_id"], name: "index_projects_on_public_id", unique: true
    t.index ["studio_id"], name: "index_projects_on_studio_id"
    t.index ["template_id"], name: "index_projects_on_template_id"
    t.check_constraint "budget_amount >= 0::numeric", name: "project_budget_nonnegative"
    t.check_constraint "parent_id IS NULL OR parent_id <> id", name: "projects_not_self_parent"
    t.check_constraint "status::text = ANY (ARRAY['active'::character varying::text, 'on_hold'::character varying::text, 'complete'::character varying::text, 'archived'::character varying::text])", name: "projects_valid_status"
    t.check_constraint "visibility::text = ANY (ARRAY['studio'::character varying::text, 'private'::character varying::text])", name: "projects_valid_visibility"
  end

  create_table "reviews", force: :cascade do |t|
    t.text "body"
    t.datetime "created_at", null: false
    t.bigint "engagement_id"
    t.string "outcome", null: false
    t.bigint "submission_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.index ["engagement_id"], name: "index_reviews_on_engagement_id"
    t.index ["submission_id"], name: "index_reviews_on_submission_id", unique: true
    t.index ["user_id"], name: "index_reviews_on_user_id"
  end

  create_table "sessions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "ip_address"
    t.datetime "updated_at", null: false
    t.string "user_agent"
    t.bigint "user_id", null: false
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "settlements", force: :cascade do |t|
    t.decimal "amount", precision: 12, scale: 2, null: false
    t.datetime "created_at", null: false
    t.bigint "money_entry_id", null: false
    t.date "occurred_on", null: false
    t.string "reference"
    t.string "request_key", null: false
    t.string "reversal_reason", limit: 500
    t.datetime "reversed_at"
    t.bigint "reversed_by_id"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["money_entry_id", "request_key"], name: "index_settlements_on_money_entry_id_and_request_key", unique: true
    t.index ["money_entry_id"], name: "index_settlements_on_money_entry_id"
    t.index ["reversed_by_id"], name: "index_settlements_on_reversed_by_id"
    t.index ["user_id"], name: "index_settlements_on_user_id"
    t.check_constraint "amount > 0::numeric", name: "settlements_positive"
  end

  create_table "studios", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "currency", default: "USD", null: false
    t.string "name", null: false
    t.string "public_id", null: false
    t.string "time_zone", default: "UTC", null: false
    t.datetime "updated_at", null: false
    t.boolean "client_item_visibility_enabled", default: false, null: false
    t.boolean "pm_assistant_enabled", default: false, null: false
    t.index ["public_id"], name: "index_studios_on_public_id", unique: true
    t.check_constraint "char_length(btrim(name::text)) >= 1 AND char_length(btrim(name::text)) <= 100", name: "studios_valid_name"
  end

  create_table "submissions", force: :cascade do |t|
    t.text "body"
    t.datetime "created_at", null: false
    t.bigint "deliverable_id", null: false
    t.bigint "engagement_id"
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.index ["deliverable_id"], name: "index_submissions_on_deliverable_id"
    t.index ["engagement_id"], name: "index_submissions_on_engagement_id"
    t.index ["user_id"], name: "index_submissions_on_user_id"
  end

  create_table "subtasks", force: :cascade do |t|
    t.bigint "task_id", null: false
    t.string "title", null: false
    t.boolean "done", default: false, null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["task_id"], name: "index_subtasks_on_task_id"
  end

  create_table "task_reads", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "task_id", null: false
    t.datetime "last_read_at", null: false
    t.index ["task_id"], name: "index_task_reads_on_task_id"
    t.index ["user_id", "task_id"], name: "index_task_reads_on_user_id_and_task_id", unique: true
  end

  create_table "tasks", force: :cascade do |t|
    t.bigint "assigned_by_id"
    t.bigint "assignee_id"
    t.datetime "created_at", null: false
    t.bigint "created_by_id"
    t.datetime "deleted_at"
    t.text "description", default: "", null: false
    t.integer "lock_version", default: 0, null: false
    t.bigint "phase_id"
    t.integer "position", default: 0, null: false
    t.bigint "project_id", null: false
    t.string "public_id", null: false
    t.string "status", default: "todo", null: false
    t.date "target_on"
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.boolean "visible_to_clients", default: false, null: false
    t.index ["assigned_by_id"], name: "index_tasks_on_assigned_by_id"
    t.index ["assignee_id"], name: "index_tasks_on_assignee_id"
    t.index ["created_by_id"], name: "index_tasks_on_created_by_id"
    t.index ["phase_id"], name: "index_tasks_on_phase_id"
    t.index ["project_id", "phase_id", "position"], name: "index_tasks_on_project_id_and_phase_id_and_position"
    t.index ["project_id"], name: "index_shared_tasks_on_project", where: "visible_to_clients"
    t.index ["project_id"], name: "index_tasks_on_project_id"
    t.index ["public_id"], name: "index_tasks_on_public_id", unique: true
    t.check_constraint "\"position\" >= 0", name: "tasks_position_nonnegative"
  end

  create_table "templates", force: :cascade do |t|
    t.string "category", null: false
    t.datetime "created_at", null: false
    t.text "description"
    t.string "key", null: false
    t.integer "lock_version", default: 0, null: false
    t.string "name", null: false
    t.string "public_id", null: false
    t.jsonb "structure", default: {}, null: false
    t.bigint "studio_id"
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_templates_on_key", unique: true, where: "(studio_id IS NULL)"
    t.index ["public_id"], name: "index_templates_on_public_id", unique: true
    t.index ["studio_id", "key"], name: "index_templates_on_studio_id_and_key", unique: true
    t.index ["studio_id"], name: "index_templates_on_studio_id"
  end

  create_table "users", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "email_address", null: false
    t.string "name", null: false
    t.string "password_digest", null: false
    t.datetime "updated_at", null: false
    t.index ["email_address"], name: "index_users_on_email_address", unique: true
    t.check_constraint "email_address::text = lower(btrim(email_address::text))", name: "users_normalized_email"
  end

  create_table "work_dependencies", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "dependent_id", null: false
    t.string "dependent_type", null: false
    t.string "explanation", limit: 500
    t.bigint "prerequisite_id", null: false
    t.string "prerequisite_type", null: false
    t.string "public_id", null: false
    t.datetime "removed_at"
    t.bigint "removed_by_id"
    t.bigint "studio_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["dependent_type", "dependent_id"], name: "index_work_dependencies_on_dependent"
    t.index ["prerequisite_type", "prerequisite_id", "dependent_type", "dependent_id"], name: "unique_active_work_dependency", unique: true, where: "(removed_at IS NULL)"
    t.index ["prerequisite_type", "prerequisite_id"], name: "index_work_dependencies_on_prerequisite"
    t.index ["public_id"], name: "index_work_dependencies_on_public_id", unique: true
    t.index ["removed_by_id"], name: "index_work_dependencies_on_removed_by_id"
    t.index ["studio_id"], name: "index_work_dependencies_on_studio_id"
    t.index ["user_id"], name: "index_work_dependencies_on_user_id"
    t.check_constraint "(prerequisite_type::text = ANY (ARRAY['Phase'::character varying::text, 'Milestone'::character varying::text, 'Deliverable'::character varying::text, 'Task'::character varying::text])) AND (dependent_type::text = ANY (ARRAY['Phase'::character varying::text, 'Milestone'::character varying::text, 'Deliverable'::character varying::text, 'Task'::character varying::text]))", name: "work_dependency_types"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "board_posts", "projects"
  add_foreign_key "board_posts", "users"
  add_foreign_key "clients", "studios"
  add_foreign_key "comments", "engagements"
  add_foreign_key "comments", "projects"
  add_foreign_key "comments", "users"
  add_foreign_key "conversations", "engagements"
  add_foreign_key "conversations", "projects"
  add_foreign_key "decision_changes", "decisions"
  add_foreign_key "decision_changes", "users"
  add_foreign_key "decisions", "decisions", column: "superseded_by_id"
  add_foreign_key "decisions", "engagements"
  add_foreign_key "decisions", "projects"
  add_foreign_key "decisions", "users"
  add_foreign_key "deliverable_shares", "deliverables"
  add_foreign_key "deliverable_shares", "engagements"
  add_foreign_key "deliverables", "phases", column: ["phase_id", "project_id"], primary_key: ["id", "project_id"]
  add_foreign_key "deliverables", "projects"
  add_foreign_key "email_identities", "users", column: "requested_by_id"
  add_foreign_key "engagement_projects", "engagements"
  add_foreign_key "engagement_projects", "projects"
  add_foreign_key "engagements", "people"
  add_foreign_key "engagements", "phases"
  add_foreign_key "engagements", "projects"
  add_foreign_key "engagements", "studios"
  add_foreign_key "guest_return_links", "engagements"
  add_foreign_key "guest_sessions", "engagements"
  add_foreign_key "impact_notes", "projects"
  add_foreign_key "impact_notes", "users"
  add_foreign_key "invitations", "studios"
  add_foreign_key "memberships", "studios"
  add_foreign_key "memberships", "users"
  add_foreign_key "mentions", "people"
  add_foreign_key "messages", "conversations"
  add_foreign_key "messages", "engagements"
  add_foreign_key "messages", "users"
  add_foreign_key "milestones", "phases", column: ["phase_id", "project_id"], primary_key: ["id", "project_id"]
  add_foreign_key "milestones", "projects"
  add_foreign_key "money_changes", "money_entries"
  add_foreign_key "money_changes", "users"
  add_foreign_key "money_entries", "engagements"
  add_foreign_key "money_entries", "people"
  add_foreign_key "money_entries", "phases"
  add_foreign_key "money_entries", "projects"
  add_foreign_key "notifications", "engagements"
  add_foreign_key "notifications", "studios"
  add_foreign_key "notifications", "users"
  add_foreign_key "people", "clients"
  add_foreign_key "people", "studios"
  add_foreign_key "people", "users"
  add_foreign_key "phases", "projects"
  add_foreign_key "plan_changes", "projects"
  add_foreign_key "plan_changes", "users"
  add_foreign_key "pm_assistant_runs", "pm_assistant_threads"
  add_foreign_key "pm_assistant_runs", "studios"
  add_foreign_key "pm_assistant_runs", "users"
  add_foreign_key "pm_assistant_threads", "projects"
  add_foreign_key "pm_assistant_threads", "studios"
  add_foreign_key "pm_assistant_threads", "users"
  add_foreign_key "project_memberships", "projects"
  add_foreign_key "project_memberships", "users"
  add_foreign_key "project_preferences", "projects"
  add_foreign_key "project_preferences", "users"
  add_foreign_key "projects", "clients"
  add_foreign_key "projects", "projects", column: ["parent_id", "studio_id"], primary_key: ["id", "studio_id"]
  add_foreign_key "projects", "studios"
  add_foreign_key "projects", "templates"
  add_foreign_key "reviews", "engagements"
  add_foreign_key "reviews", "submissions"
  add_foreign_key "reviews", "users"
  add_foreign_key "sessions", "users"
  add_foreign_key "settlements", "money_entries"
  add_foreign_key "settlements", "users"
  add_foreign_key "settlements", "users", column: "reversed_by_id"
  add_foreign_key "submissions", "deliverables"
  add_foreign_key "submissions", "engagements"
  add_foreign_key "submissions", "users"
  add_foreign_key "subtasks", "tasks"
  add_foreign_key "task_reads", "tasks"
  add_foreign_key "task_reads", "users"
  add_foreign_key "tasks", "people", column: "assignee_id"
  add_foreign_key "tasks", "phases"
  add_foreign_key "tasks", "projects"
  add_foreign_key "tasks", "users", column: "assigned_by_id"
  add_foreign_key "tasks", "users", column: "created_by_id"
  add_foreign_key "templates", "studios"
  add_foreign_key "work_dependencies", "studios"
  add_foreign_key "work_dependencies", "users"
  add_foreign_key "work_dependencies", "users", column: "removed_by_id"
end
