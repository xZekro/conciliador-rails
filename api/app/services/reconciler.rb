# Corre el motor sobre lo que sigue abierto y deja las propuestas en la base.
# Nada se aplica solo: aun lo que el motor llama "auto" queda como `sugerida` hasta que alguien confirme.
# Las propuestas pendientes se recalculan en cada corrida; las confirmadas y las rechazadas se respetan.
class Reconciler
  Summary = Data.define(:sugeridas, :por_revisar, :sin_match_abonos, :sin_match_facturas, :nc_sin_aplicar)

  def self.call(options = Conciliacion::Options.defaults)
    ActiveRecord::Base.transaction do
      Match.pendientes.destroy_all
      movements = Movement.open.order(:id).map { |m| Conciliacion::Movement.new(id: m.id, fecha: m.fecha, glosa: m.glosa, monto: m.monto) }
      invoices = Invoice.abiertas.order(:id).map { |i| to_engine(i) }

      rejected = Match.where(status: "rechazada").includes(:match_items).map { |m| [ m.movement_id, m.match_items.map(&:invoice_id).sort ] }.to_set
      cands = Conciliacion::Matcher.candidates(movements, invoices, options)
                                   .reject { |c| rejected.include?([ c.movement.id, c.invoices.map(&:id).sort ]) }
      result = Conciliacion::Matcher.assign(cands, movements, invoices, options)

      result.matches.each do |m|
        rec = Match.create!(movement_id: m.movement_id, kind: m.kind.to_s, score: m.score, reasons: m.reasons,
                            status: m.status == :auto ? "sugerida" : "revisar")
        m.aplicado.each { |inv_id, v| rec.match_items.create!(invoice_id: inv_id, aplicado: v) }
      end
      AuditEvent.log("conciliacion_ejecutada", nil, { propuestas: result.matches.length })
      Summary.new(
        sugeridas: result.matches.count { |m| m.status == :auto }, por_revisar: result.matches.count { |m| m.status == :revisar },
        sin_match_abonos: result.unmatched_movements.length, sin_match_facturas: result.unmatched_invoices.length,
        nc_sin_aplicar: result.nc_sin_aplicar.length
      )
    end
  end

  def self.to_engine(i)
    Conciliacion::Invoice.new(id: i.id, folio: i.folio, rut: i.rut, razon_social: i.razon_social, monto: i.monto, emision: i.emision,
                              vencimiento: i.vencimiento, tipo_dte: i.tipo_dte, saldo: i.saldo, folio_referencia: i.folio_referencia)
  end
end
