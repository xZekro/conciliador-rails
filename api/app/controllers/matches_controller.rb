class MatchesController < ApplicationController
  def index
    scope = Match.includes(:movement, match_items: :invoice).order(score: :desc, id: :asc)
    scope = scope.where(status: params[:status]) if params[:status].present?
    render json: { matches: scope.map { |m| serialize(m) } }
  end

  def show = render(json: serialize(find))

  def confirm = render(json: serialize(DecideMatch.confirm(find)))

  def reject = render(json: serialize(DecideMatch.reject(find)))

  private

  def find = Match.includes(:movement, match_items: :invoice).find(params[:id])

  def serialize(m)
    {
      id: m.id, kind: m.kind, status: m.status, score: m.score, reasons: m.reasons, confirmable: m.confirmable?,
      movement: { id: m.movement.id, fecha: m.movement.fecha, glosa: m.movement.glosa, monto: m.movement.monto },
      invoices: m.match_items.map { |it| { id: it.invoice_id, folio: it.invoice.folio, rut: it.invoice.rut, aplicado: it.aplicado } },
      decided_at: m.decided_at
    }
  end
end
