# Guarda lo que leyó CsvImport. Todo o nada por archivo (una transacción) y sin duplicar:
# - abonos: la clave natural evita repetir un abono si dos cartolas se traslapan;
# - facturas: si el documento ya existe se deja como está (su saldo lo mueven las confirmaciones).
class Importer
  Result = Data.define(:statement, :new_count, :duplicate_count, :errors, :cargos_ignored)

  def self.movements(text, filename: nil)
    parsed = Conciliacion::CsvImport.movements(text)
    stmt = nil
    new_count = dup_count = 0
    ActiveRecord::Base.transaction do
      stmt = BankStatement.create!(filename: filename)
      seen = Hash.new(0)
      parsed.rows.each do |r|
        base = [ r[:fecha], r[:monto], Conciliacion::Normalize.normalize_text(r[:glosa]), r[:referencia].to_s.upcase ]
        seen[base] += 1
        key = Movement.natural_key_for(fecha: r[:fecha], monto: r[:monto], glosa: r[:glosa], referencia: r[:referencia], ocurrencia: seen[base])
        if Movement.exists?(natural_key: key)
          dup_count += 1
        else
          stmt.movements.create!(fecha: r[:fecha], glosa: r[:glosa], monto: r[:monto], referencia: r[:referencia], natural_key: key)
          new_count += 1
        end
      end
      stmt.update!(rows_total: parsed.rows.length, rows_new: new_count, rows_duplicate: dup_count,
                   cargos_ignored: parsed.skipped, errors_detail: parsed.errors)
      AuditEvent.log("cartola_importada", stmt, { nuevos: new_count, duplicados: dup_count, cargos_ignorados: parsed.skipped, errores: parsed.errors.length })
    end
    Result.new(stmt, new_count, dup_count, parsed.errors, parsed.skipped)
  end

  def self.invoices(text)
    parsed = Conciliacion::CsvImport.invoices(text)
    new_count = dup_count = 0
    ActiveRecord::Base.transaction do
      parsed.rows.each do |r|
        if Invoice.exists?(rut: r[:rut], tipo_dte: r[:tipo_dte], folio: r[:folio])
          dup_count += 1
        else
          Invoice.create!(r)
          new_count += 1
        end
      end
      AuditEvent.log("facturas_importadas", nil, { nuevas: new_count, duplicadas: dup_count, errores: parsed.errors.length })
    end
    Result.new(nil, new_count, dup_count, parsed.errors, 0)
  end
end
