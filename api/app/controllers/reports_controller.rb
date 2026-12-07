class ReportsController < ApplicationController
  # Resumen para el cierre del día. Los cargos y los duplicados ignorados se cuentan, no se esconden.
  def summary
    pendientes = Match.pendientes
    render json: {
      cartolas: BankStatement.count,
      abonos: Movement.count,
      abonos_duplicados_ignorados: BankStatement.sum(:rows_duplicate),
      cargos_ignorados: BankStatement.sum(:cargos_ignored),
      filas_con_error: BankStatement.sum("jsonb_array_length(errors_detail)"),
      conciliados: Match.confirmada.count,
      monto_conciliado: MatchItem.where(match_id: Match.confirmada.select(:id)).sum(:aplicado),
      propuestas_pendientes: pendientes.count,
      abonos_sin_propuesta: Movement.open.where.not(id: pendientes.select(:movement_id)).count,
      facturas_con_saldo: Invoice.abiertas.where.not(tipo_dte: 61).count,
      saldo_por_cobrar: Invoice.abiertas.where.not(tipo_dte: 61).sum(:saldo)
    }
  end
end
