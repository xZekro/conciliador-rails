require "csv"

module Conciliacion
  # Lectura de cartolas y listados de facturas en CSV (separador ; o ,). Una fila mala nunca lanza:
  # queda en `errors` con su número de fila (el encabezado es la 1) y el motivo.
  module CsvImport
    MAX_ROWS = 10_000

    Parsed = Data.define(:rows, :errors, :skipped)

    module_function

    def read(text)
      text = text.to_s.dup.force_encoding("UTF-8").delete_prefix("﻿")
      text = text.scrub("?") unless text.valid_encoding?
      first = text.lines.first.to_s
      sep = first.count(";") > first.count(",") ? ";" : ","
      CSV.parse(text, col_sep: sep, skip_blanks: true).reject { |r| r.compact.all? { |c| c.to_s.strip.empty? } }
    rescue CSV::MalformedCSVError => e
      raise ArgumentError, "CSV mal formado: #{e.message}"
    end

    def norm_header(h) = Normalize.normalize_text(h.to_s).tr(" ", "_")

    # Devuelve { col: ->(names){index|nil}, rows: [[cells, row_number]] }
    def table(text)
      all = read(text)
      return nil if all.empty?
      raise ArgumentError, "demasiadas filas (máximo #{MAX_ROWS})" if all.length > MAX_ROWS + 1
      keys = all.first.map { |h| norm_header(h) }
      col = ->(names) { names.filter_map { |n| keys.index(n) }.first }
      { col: col, rows: all.drop(1).each_with_index.map { |cells, i| [ cells, i + 2 ] } }
    end

    def cell(cells, idx) = idx ? cells[idx].to_s.strip : ""

    def missing(what, aliases) = { row: 1, reason: %(falta la columna obligatoria "#{what}" (también se acepta: #{aliases.join(', ')})) }

    # Cartola: fecha, glosa (descripcion|detalle), monto (abono). Opcional: referencia (n_operacion).
    # Los cargos (monto <= 0, o fila con cargo y abono vacío) no son abonos: se cuentan en `skipped`.
    def movements(text)
      t = table(text) or return Parsed.new([], [ { row: 1, reason: "el archivo está vacío" } ], 0)
      c = t[:col]
      cf, cg, cm = c.(%w[fecha]), c.(%w[glosa descripcion detalle]), c.(%w[abono monto])
      ccargo, cref = c.(%w[cargo]), c.(%w[referencia n_operacion numero_operacion])
      head = []
      head << missing("fecha", %w[fecha]) unless cf
      head << missing("glosa", %w[descripcion detalle]) unless cg
      head << missing("monto", %w[abono]) unless cm
      return Parsed.new([], head, 0) if head.any?

      rows = []
      errors = []
      skipped = 0
      t[:rows].each do |cells, line|
        errs = []
        fecha = Normalize.parse_date(cell(cells, cf))
        errs << (cell(cells, cf).empty? ? "fecha vacía" : %(fecha inválida "#{cell(cells, cf)}")) unless fecha
        raw = cell(cells, cm)
        if raw.empty? && ccargo && !cell(cells, ccargo).empty?
          skipped += 1
          next
        end
        monto = nil
        if raw.empty?
          errs << "monto vacío"
        elsif (monto = Normalize.parse_clp(raw)).nil?
          errs << %(monto inválido "#{raw}")
        end
        if errs.any?
          errors << { row: line, reason: errs.join("; ") }
          next
        end
        if monto <= 0
          skipped += 1
          next
        end
        rows << { fecha: fecha, glosa: cell(cells, cg), monto: monto, referencia: cell(cells, cref).presence }
      end
      Parsed.new(rows, errors, skipped)
    end

    # Facturas: folio, rut, razon_social (cliente), monto, emision, vencimiento. Opcionales: tipo_dte (33),
    # saldo (= monto) y folio_referencia (para notas de crédito).
    def invoices(text)
      t = table(text) or return Parsed.new([], [ { row: 1, reason: "el archivo está vacío" } ], 0)
      c = t[:col]
      ix = { folio: c.(%w[folio]), rut: c.(%w[rut]), razon: c.(%w[razon_social cliente]), monto: c.(%w[monto]),
             emision: c.(%w[emision]), venc: c.(%w[vencimiento]), tipo: c.(%w[tipo_dte]), saldo: c.(%w[saldo]), ref: c.(%w[folio_referencia]) }
      head = { folio: %w[folio], rut: %w[rut], razon: %w[razon_social cliente], monto: %w[monto], emision: %w[emision], venc: %w[vencimiento] }
               .filter_map { |k, names| missing(names.first, names.drop(1)) unless ix[k] }
      return Parsed.new([], head, 0) if head.any?

      rows = []
      errors = []
      seen = {}
      t[:rows].each do |cells, line|
        errs = []
        folio = cell(cells, ix[:folio])
        errs << "folio vacío" if folio.empty?
        rut = cell(cells, ix[:rut])
        errs << %(RUT inválido "#{rut}") unless Normalize.valid_rut?(rut)
        monto = Normalize.parse_clp(cell(cells, ix[:monto]))
        errs << %(monto inválido "#{cell(cells, ix[:monto])}") unless monto&.positive?
        emision = Normalize.parse_date(cell(cells, ix[:emision]))
        errs << %(fecha de emisión inválida "#{cell(cells, ix[:emision])}") unless emision
        venc = Normalize.parse_date(cell(cells, ix[:venc]))
        errs << %(fecha de vencimiento inválida "#{cell(cells, ix[:venc])}") unless venc
        raw_tipo = cell(cells, ix[:tipo])
        tipo = raw_tipo.empty? ? 33 : (raw_tipo.match?(/\A\d+\z/) ? raw_tipo.to_i : nil)
        errs << %(tipo_dte inválido "#{raw_tipo}" (use 33, 34 o 61)) unless [ 33, 34, 61 ].include?(tipo)
        saldo = monto
        raw_saldo = cell(cells, ix[:saldo])
        unless raw_saldo.empty?
          saldo = Normalize.parse_clp(raw_saldo)
          errs << %(saldo inválido "#{raw_saldo}" (debe estar entre 0 y el monto)) if saldo.nil? || saldo.negative? || (monto && saldo > monto)
        end
        key = "#{Normalize.clean_rut(rut)}|#{tipo}|#{Normalize.norm_folio(folio)}"
        errs << "documento duplicado (RUT, tipo y folio ya aparecen en la fila #{seen[key]})" if errs.empty? && seen.key?(key)
        if errs.any?
          errors << { row: line, reason: errs.join("; ") }
          next
        end
        seen[key] = line
        rows << { folio: Normalize.norm_folio(folio), rut: Normalize.clean_rut(rut), razon_social: cell(cells, ix[:razon]), monto: monto,
                  emision: emision, vencimiento: venc, tipo_dte: tipo, saldo: saldo, folio_referencia: cell(cells, ix[:ref]).presence }
      end
      Parsed.new(rows, errors, 0)
    end
  end
end
