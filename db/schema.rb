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

ActiveRecord::Schema[8.1].define(version: 2026_12_15_090000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "action_items", force: :cascade do |t|
    t.bigint "recording_id", null: false
    t.integer "position", null: false
    t.string "description", null: false
    t.string "owner"
    t.date "due_on"
    t.integer "transcript_at_ms"
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["recording_id", "position"], name: "index_action_items_on_recording_id_and_position", unique: true
  end

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "api_tokens", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "name", null: false
    t.string "token_digest", null: false
    t.datetime "last_used_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "oauth_grant_id"
    t.datetime "expires_at"
    t.index ["oauth_grant_id"], name: "index_api_tokens_on_oauth_grant_id"
    t.index ["token_digest"], name: "index_api_tokens_on_token_digest", unique: true
    t.index ["user_id"], name: "index_api_tokens_on_user_id"
  end

  create_table "device_authorizations", force: :cascade do |t|
    t.string "device_code_digest", null: false
    t.string "user_code", null: false
    t.string "client_name", null: false
    t.bigint "user_id"
    t.datetime "expires_at", null: false
    t.datetime "approved_at"
    t.datetime "denied_at"
    t.datetime "redeemed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["device_code_digest"], name: "index_device_authorizations_on_device_code_digest", unique: true
    t.index ["expires_at"], name: "index_device_authorizations_on_expires_at"
    t.index ["user_code"], name: "index_device_authorizations_on_user_code", unique: true
    t.index ["user_id"], name: "index_device_authorizations_on_user_id"
  end

  create_table "google_calendar_connections", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "email", null: false
    t.text "refresh_token", null: false
    t.text "access_token"
    t.datetime "access_token_expires_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_google_calendar_connections_on_user_id", unique: true
  end

  create_table "note_templates", force: :cascade do |t|
    t.bigint "user_id"
    t.string "name", null: false
    t.text "sections", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "name"], name: "index_note_templates_on_user_id_and_name", unique: true, nulls_not_distinct: true
  end

  create_table "oauth_authorization_codes", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "oauth_client_id", null: false
    t.string "code_digest", null: false
    t.string "code_challenge", null: false
    t.string "redirect_uri", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["code_digest"], name: "index_oauth_authorization_codes_on_code_digest", unique: true
    t.index ["oauth_client_id"], name: "index_oauth_authorization_codes_on_oauth_client_id"
    t.index ["user_id"], name: "index_oauth_authorization_codes_on_user_id"
  end

  create_table "oauth_clients", force: :cascade do |t|
    t.string "client_id", null: false
    t.string "name", null: false
    t.jsonb "redirect_uris", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "metadata_expires_at"
    t.index ["client_id"], name: "index_oauth_clients_on_client_id", unique: true
  end

  create_table "oauth_grants", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "oauth_client_id", null: false
    t.string "refresh_token_digest", null: false
    t.datetime "refresh_token_expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["oauth_client_id"], name: "index_oauth_grants_on_oauth_client_id"
    t.index ["refresh_token_digest"], name: "index_oauth_grants_on_refresh_token_digest", unique: true
    t.index ["user_id", "oauth_client_id"], name: "index_oauth_grants_on_user_id_and_oauth_client_id", unique: true
    t.index ["user_id"], name: "index_oauth_grants_on_user_id"
  end

  create_table "recordings", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "title", null: false
    t.datetime "started_at"
    t.string "status", default: "uploaded", null: false
    t.text "notes"
    t.text "draft_transcript"
    t.text "summary"
    t.jsonb "decisions", default: [], null: false
    t.jsonb "follow_ups", default: [], null: false
    t.string "failure_message"
    t.datetime "processed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "transcribed_on", default: "server", null: false
    t.jsonb "calendar_attendees", default: [], null: false
    t.jsonb "notes_typed_at_ms", default: [], null: false
    t.jsonb "enhanced_notes", default: [], null: false
    t.datetime "enhanced_notes_edited_at"
    t.string "template_name"
    t.text "template_sections"
    t.index "(((((setweight(to_tsvector('english'::regconfig, (title)::text), 'A'::\"char\") || setweight(to_tsvector('english'::regconfig, COALESCE(summary, ''::text)), 'B'::\"char\")) || setweight(to_tsvector('english'::regconfig, COALESCE(notes, ''::text)), 'B'::\"char\")) || setweight(to_tsvector('english'::regconfig, jsonb_path_query_array(enhanced_notes, '$[*].\"text\"'::jsonpath)), 'B'::\"char\")) || setweight(to_tsvector('english'::regconfig, (decisions || follow_ups)), 'C'::\"char\")))", name: "index_recordings_on_search", using: :gin
    t.index ["created_at"], name: "index_recordings_on_created_at"
    t.index ["user_id", "created_at"], name: "index_recordings_on_user_id_and_created_at"
  end

  create_table "server_settings", force: :cascade do |t|
    t.string "transcription_location", default: "server", null: false
    t.boolean "desktop_uploads_audio", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "retention_days"
    t.check_constraint "id = 1", name: "server_settings_single_row"
    t.check_constraint "retention_days >= 1 AND retention_days <= 3650", name: "server_settings_retention_interval"
  end

  create_table "sessions", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "transcript_segments", force: :cascade do |t|
    t.bigint "recording_id", null: false
    t.string "speaker", null: false
    t.integer "starts_at_ms", null: false
    t.integer "ends_at_ms", null: false
    t.text "text", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "to_tsvector('english'::regconfig, text)", name: "index_transcript_segments_on_search", using: :gin
    t.index ["recording_id", "starts_at_ms"], name: "index_transcript_segments_on_recording_id_and_starts_at_ms"
  end

  create_table "users", force: :cascade do |t|
    t.string "email_address", null: false
    t.string "password_digest", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "admin", default: false, null: false
    t.datetime "joined_at"
    t.string "oidc_issuer"
    t.string "oidc_subject"
    t.string "default_template_key"
    t.index ["email_address"], name: "index_users_on_email_address", unique: true
    t.index ["oidc_issuer", "oidc_subject"], name: "index_users_on_oidc_issuer_and_oidc_subject", unique: true
    t.check_constraint "(oidc_issuer IS NULL) = (oidc_subject IS NULL)", name: "users_complete_oidc_identity"
  end

  add_foreign_key "action_items", "recordings"
  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "api_tokens", "oauth_grants"
  add_foreign_key "api_tokens", "users"
  add_foreign_key "device_authorizations", "users"
  add_foreign_key "google_calendar_connections", "users"
  add_foreign_key "note_templates", "users"
  add_foreign_key "oauth_authorization_codes", "oauth_clients"
  add_foreign_key "oauth_authorization_codes", "users"
  add_foreign_key "oauth_grants", "oauth_clients"
  add_foreign_key "oauth_grants", "users"
  add_foreign_key "recordings", "users"
  add_foreign_key "sessions", "users"
  add_foreign_key "transcript_segments", "recordings"
end
