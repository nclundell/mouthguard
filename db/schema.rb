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

ActiveRecord::Schema[8.1].define(version: 2026_12_05_000000) do
  create_table "action_text_rich_texts", force: :cascade do |t|
    t.string "name", null: false
    t.text "body"
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["record_type", "record_id", "name"], name: "index_action_text_rich_texts_uniqueness", unique: true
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

  create_table "comment_mentions", force: :cascade do |t|
    t.integer "comment_id", null: false
    t.integer "user_id", null: false
    t.datetime "read_at"
    t.datetime "dismissed_at"
    t.index ["comment_id", "user_id"], name: "index_comment_mentions_on_comment_id_and_user_id", unique: true
    t.index ["comment_id"], name: "index_comment_mentions_on_comment_id"
    t.index ["user_id"], name: "index_comment_mentions_on_user_id"
  end

  create_table "comments", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "game_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "season"
    t.index ["game_id"], name: "index_comments_on_game_id"
    t.index ["user_id"], name: "index_comments_on_user_id"
  end

  create_table "games", force: :cascade do |t|
    t.integer "cfbd_id", null: false
    t.integer "season"
    t.datetime "start"
    t.boolean "completed"
    t.integer "attendance"
    t.integer "venue_id"
    t.integer "home_id"
    t.integer "home_points"
    t.json "home_line_scores"
    t.integer "away_id"
    t.integer "away_points"
    t.json "away_line_scores"
    t.string "highlights"
    t.string "notes"
    t.string "tv"
    t.string "status"
    t.string "period"
    t.string "clock"
    t.string "situation"
    t.string "possession"
    t.string "last_play"
    t.boolean "playoff"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["away_id"], name: "index_games_on_away_id"
    t.index ["cfbd_id"], name: "index_games_on_cfbd_id", unique: true
    t.index ["home_id"], name: "index_games_on_home_id"
    t.index ["venue_id"], name: "index_games_on_venue_id"
  end

  create_table "legends", force: :cascade do |t|
    t.integer "season"
    t.string "name"
    t.integer "user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_legends_on_user_id"
  end

  create_table "picks", force: :cascade do |t|
    t.integer "game_id", null: false
    t.integer "user_id", null: false
    t.integer "team_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "correct"
    t.index ["game_id", "user_id"], name: "index_picks_on_game_id_and_user_id", unique: true
    t.index ["game_id"], name: "index_picks_on_game_id"
    t.index ["team_id"], name: "index_picks_on_team_id"
    t.index ["user_id"], name: "index_picks_on_user_id"
  end

  create_table "sessions", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "teams", force: :cascade do |t|
    t.integer "cfbd_id", null: false
    t.string "school"
    t.string "mascot"
    t.string "abbreviation"
    t.json "alternate_names"
    t.string "conference"
    t.string "color"
    t.string "alternate_color"
    t.json "logos"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cfbd_id"], name: "index_teams_on_cfbd_id", unique: true
  end

  create_table "users", force: :cascade do |t|
    t.string "email_address", null: false
    t.string "password_digest", null: false
    t.string "first_name", null: false
    t.string "last_name", null: false
    t.string "display_name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email_address"], name: "index_users_on_email_address", unique: true
  end

  create_table "venues", force: :cascade do |t|
    t.integer "cfbd_id", null: false
    t.string "name"
    t.string "city"
    t.string "state"
    t.string "zip"
    t.string "country_code"
    t.string "timezone"
    t.integer "capacity"
    t.integer "construction_year"
    t.boolean "grass"
    t.boolean "dome"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cfbd_id"], name: "index_venues_on_cfbd_id", unique: true
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "comment_mentions", "comments"
  add_foreign_key "comment_mentions", "users"
  add_foreign_key "comments", "games"
  add_foreign_key "comments", "users"
  add_foreign_key "games", "teams", column: "away_id"
  add_foreign_key "games", "teams", column: "home_id"
  add_foreign_key "games", "venues"
  add_foreign_key "legends", "users"
  add_foreign_key "picks", "games"
  add_foreign_key "picks", "teams"
  add_foreign_key "picks", "users"
  add_foreign_key "sessions", "users"
end
