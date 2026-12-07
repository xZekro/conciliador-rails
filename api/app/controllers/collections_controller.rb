class CollectionsController < ApplicationController
  def index
    r = CollectionsReport.call
    render json: { hoy: Time.zone.today, clientes: r.clientes.map(&:to_h), excluidas: r.excluidas.map(&:to_h) }
  end
end
