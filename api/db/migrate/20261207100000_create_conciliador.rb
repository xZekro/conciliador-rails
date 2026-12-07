class CreateConciliador < ActiveRecord::Migration[8.1]
  def change
    create_table :bank_statements do |t|
      t.string :filename
      t.integer :rows_total, null: false, default: 0
      t.integer :rows_new, null: false, default: 0
      t.integer :rows_duplicate, null: false, default: 0
      t.integer :cargos_ignored, null: false, default: 0
      t.jsonb :errors_detail, null: false, default: []
      t.timestamps
    end

    create_table :movements do |t|
      t.references :bank_statement, null: false, foreign_key: true
      t.date :fecha, null: false
      t.text :glosa, null: false
      t.bigint :monto, null: false
      t.string :referencia
      # Clave natural: sha256(fecha|monto|glosa normalizada|referencia|n.º de ocurrencia). Evita duplicar
      # abonos cuando dos cartolas se traslapan, sin perder dos pagos reales idénticos del mismo archivo.
      t.string :natural_key, null: false
      t.timestamps
    end
    add_index :movements, :natural_key, unique: true
    add_check_constraint :movements, "monto > 0", name: "movements_monto_positivo"

    create_table :invoices do |t|
      t.string :folio, null: false
      t.string :rut, null: false # limpio, sin puntos ni guion: "761234501"
      t.string :razon_social, null: false
      t.bigint :monto, null: false
      t.date :emision, null: false
      t.date :vencimiento, null: false
      t.integer :tipo_dte, null: false, default: 33
      t.bigint :saldo, null: false
      t.string :folio_referencia
      t.timestamps
    end
    add_index :invoices, %i[rut tipo_dte folio], unique: true
    add_check_constraint :invoices, "saldo >= 0 AND saldo <= monto", name: "invoices_saldo_en_rango"
    add_check_constraint :invoices, "tipo_dte IN (33, 34, 61)", name: "invoices_tipo_dte_valido"

    create_table :matches do |t|
      t.references :movement, null: false, foreign_key: true
      t.string :kind, null: false      # exacto | agrupado | parcial | tolerancia
      t.string :status, null: false    # sugerida | revisar | confirmada | rechazada
      t.integer :score, null: false
      t.jsonb :reasons, null: false, default: []
      t.datetime :decided_at
      t.timestamps
    end
    # Un abono solo puede estar confirmado una vez.
    add_index :matches, :movement_id, unique: true, where: "status = 'confirmada'", name: "index_matches_one_confirmed_per_movement"

    create_table :match_items do |t|
      t.references :match, null: false, foreign_key: true
      t.references :invoice, null: false, foreign_key: true
      t.bigint :aplicado, null: false
      t.timestamps
    end
    add_index :match_items, %i[match_id invoice_id], unique: true
    add_check_constraint :match_items, "aplicado > 0", name: "match_items_aplicado_positivo"

    # Bitácora de solo agregar: se escribe, no se edita ni se borra.
    create_table :audit_events do |t|
      t.string :action, null: false
      t.string :subject_type
      t.bigint :subject_id
      t.jsonb :payload, null: false, default: {}
      t.datetime :created_at, null: false
    end
    add_index :audit_events, %i[subject_type subject_id]
  end
end
