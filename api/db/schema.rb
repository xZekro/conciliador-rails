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

ActiveRecord::Schema[8.1].define(version: 2026_12_07_100000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "audit_events", force: :cascade do |t|
    t.string "action", null: false
    t.string "subject_type"
    t.bigint "subject_id"
    t.jsonb "payload", default: {}, null: false
    t.datetime "created_at", null: false
    t.index ["subject_type", "subject_id"], name: "index_audit_events_on_subject_type_and_subject_id"
  end

  create_table "bank_statements", force: :cascade do |t|
    t.string "filename"
    t.integer "rows_total", default: 0, null: false
    t.integer "rows_new", default: 0, null: false
    t.integer "rows_duplicate", default: 0, null: false
    t.integer "cargos_ignored", default: 0, null: false
    t.jsonb "errors_detail", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "invoices", force: :cascade do |t|
    t.string "folio", null: false
    t.string "rut", null: false
    t.string "razon_social", null: false
    t.bigint "monto", null: false
    t.date "emision", null: false
    t.date "vencimiento", null: false
    t.integer "tipo_dte", default: 33, null: false
    t.bigint "saldo", null: false
    t.string "folio_referencia"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["rut", "tipo_dte", "folio"], name: "index_invoices_on_rut_and_tipo_dte_and_folio", unique: true
    t.check_constraint "saldo >= 0 AND saldo <= monto", name: "invoices_saldo_en_rango"
    t.check_constraint "tipo_dte = ANY (ARRAY[33, 34, 61])", name: "invoices_tipo_dte_valido"
  end

  create_table "match_items", force: :cascade do |t|
    t.bigint "match_id", null: false
    t.bigint "invoice_id", null: false
    t.bigint "aplicado", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["invoice_id"], name: "index_match_items_on_invoice_id"
    t.index ["match_id", "invoice_id"], name: "index_match_items_on_match_id_and_invoice_id", unique: true
    t.index ["match_id"], name: "index_match_items_on_match_id"
    t.check_constraint "aplicado > 0", name: "match_items_aplicado_positivo"
  end

  create_table "matches", force: :cascade do |t|
    t.bigint "movement_id", null: false
    t.string "kind", null: false
    t.string "status", null: false
    t.integer "score", null: false
    t.jsonb "reasons", default: [], null: false
    t.datetime "decided_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["movement_id"], name: "index_matches_on_movement_id"
    t.index ["movement_id"], name: "index_matches_one_confirmed_per_movement", unique: true, where: "((status)::text = 'confirmada'::text)"
  end

  create_table "movements", force: :cascade do |t|
    t.bigint "bank_statement_id", null: false
    t.date "fecha", null: false
    t.text "glosa", null: false
    t.bigint "monto", null: false
    t.string "referencia"
    t.string "natural_key", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["bank_statement_id"], name: "index_movements_on_bank_statement_id"
    t.index ["natural_key"], name: "index_movements_on_natural_key", unique: true
    t.check_constraint "monto > 0", name: "movements_monto_positivo"
  end

  add_foreign_key "match_items", "invoices"
  add_foreign_key "match_items", "matches"
  add_foreign_key "matches", "movements"
  add_foreign_key "movements", "bank_statements"
end
