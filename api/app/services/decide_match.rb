# Confirmar o rechazar una propuesta. Confirmar es lo único que mueve saldos, y solo para 1 abono <-> 1 factura
# por el monto completo; con fila bloqueada y la bitácora en la misma transacción.
class DecideMatch
  class Error < StandardError
    attr_reader :code, :status
    def initialize(code, message, status: :unprocessable_content) = (super(message); @code = code; @status = status)
  end

  def self.confirm(match)
    Match.transaction do
      match.lock!
      raise Error.new("not_pending", "la propuesta ya fue #{match.status}", status: 409) unless Match::PENDING.include?(match.status)
      unless match.confirmable?
        raise Error.new("manual_review_required", "pago parcial, agrupado o con diferencia: se revisa a mano, no se confirma por API")
      end
      item = match.match_items.first
      invoice = Invoice.lock.find(item.invoice_id)
      raise Error.new("saldo_insuficiente", "la factura ya no tiene saldo suficiente", status: 409) if invoice.saldo < item.aplicado
      raise Error.new("movement_taken", "el abono ya está conciliado", status: 409) if Match.confirmada.exists?(movement_id: match.movement_id)

      invoice.update!(saldo: invoice.saldo - item.aplicado)
      match.update!(status: "confirmada", decided_at: Time.current)
      AuditEvent.log("match_confirmado", match, { movement_id: match.movement_id, invoice_id: invoice.id, aplicado: item.aplicado })
      # Otras propuestas pendientes que usaban este abono o esta factura ya no valen: se recalculan en la próxima corrida.
      stale = Match.pendientes.where.not(id: match.id).where(movement_id: match.movement_id)
                   .or(Match.pendientes.where.not(id: match.id).where(id: MatchItem.where(invoice_id: invoice.id).select(:match_id)))
      stale.destroy_all
    end
    match
  end

  def self.reject(match)
    Match.transaction do
      match.lock!
      raise Error.new("not_pending", "la propuesta ya fue #{match.status}", status: 409) unless Match::PENDING.include?(match.status)
      match.update!(status: "rechazada", decided_at: Time.current)
      AuditEvent.log("match_rechazado", match, { movement_id: match.movement_id })
    end
    match
  end
end
