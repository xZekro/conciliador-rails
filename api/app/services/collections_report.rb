# Arma la cobranza con lo que hay en la base. "Hoy" lo pone el servidor (zona America/Santiago), no el cliente.
# Conservador: una factura con un pago pendiente de confirmar (sugerido o por revisar) no se cobra todavía.
class CollectionsReport
  def self.call(hoy: Time.zone.today)
    invoices = Invoice.order(:id).map { |i| Reconciler.to_engine(i) }
    saldos = invoices.to_h { |i| [ i.id, i.saldo ] }
    net = Conciliacion::Matcher.net_invoices(invoices)
    saldos = net.netos.merge(saldos) { |_id, neto, _bruto| neto }
    dudosas = {}
    Match.pendientes.includes(:movement, :match_items).find_each do |m|
      motivo = "posible pago pendiente de confirmar (abono del #{m.movement.fecha.strftime('%d-%m')} por #{Conciliacion::Rules.clp(m.movement.monto)})"
      m.match_items.each { |it| dudosas[it.invoice_id] ||= motivo }
    end
    Conciliacion::Collections.build(invoices: invoices, saldos: saldos, dudosas: dudosas, hoy: hoy)
  end
end
