class ImportsController < ApplicationController
  def movements
    r = Importer.movements(csv_text, filename: params[:filename].to_s.first(120).presence)
    render json: summary(r).merge(statement_id: r.statement.id, cargos_ignorados: r.cargos_ignored), status: :created
  end

  def invoices
    render json: summary(Importer.invoices(csv_text)), status: :created
  end

  private

  def summary(r) = { nuevos: r.new_count, duplicados: r.duplicate_count, errores: r.errors }
end
