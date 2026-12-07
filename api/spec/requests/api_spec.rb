require "rails_helper"

RSpec.describe "API", type: :request do
  around do |ex|
    old = ENV["API_TOKEN"]
    ENV["API_TOKEN"] = "test-token"
    ex.run
    ENV["API_TOKEN"] = old
  end

  def load_samples
    post "/imports/movements", params: fixture_csv("cartola"), headers: csv_headers
    post "/imports/invoices", params: fixture_csv("facturas"), headers: csv_headers
    post "/reconciliations", headers: auth
  end

  def match_for(folio) = Match.joins(match_items: :invoice).find_by(invoices: { folio: folio })

  describe "autenticación" do
    it "rechaza sin token" do
      get "/matches"
      expect(response).to have_http_status(:unauthorized)
      expect(json[:error][:code]).to eq "unauthorized"
    end

    it "rechaza un token equivocado" do
      get "/matches", headers: { "Authorization" => "Bearer otro" }
      expect(response).to have_http_status(:unauthorized)
    end

    it "falla cerrado si el servidor no tiene API_TOKEN" do
      ENV["API_TOKEN"] = ""
      get "/matches", headers: { "Authorization" => "Bearer " }
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "importación" do
    it "devuelve el resumen de la cartola" do
      post "/imports/movements", params: fixture_csv("cartola"), headers: csv_headers
      expect(response).to have_http_status(:created)
      expect(json).to include(nuevos: 13, duplicados: 0, cargos_ignorados: 0, errores: [])
    end

    it "reimportar la misma cartola no duplica" do
      2.times { post "/imports/movements", params: fixture_csv("cartola"), headers: csv_headers }
      expect(json).to include(nuevos: 0, duplicados: 13)
      expect(Movement.count).to eq 13
    end

    it "pide el archivo" do
      post "/imports/movements", headers: csv_headers
      expect(response).to have_http_status(:unprocessable_content)
      expect(json[:error][:code]).to eq "invalid_input"
    end

    it "rechaza archivos de más de 2 MB" do
      post "/imports/movements", params: "x" * (2.megabytes + 1), headers: csv_headers
      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  describe "conciliación" do
    before { load_samples }

    it "deja 10 propuestas y nada confirmado" do
      expect(json).to include(sugeridas: 6, por_revisar: 4, sin_match_abonos: 3, sin_match_facturas: 2)
      expect(Match.confirmada.count).to eq 0
      expect(Invoice.where.not(tipo_dte: 61).sum(:saldo)).to eq Invoice.where.not(tipo_dte: 61).sum(:monto)
    end

    it "lista por estado" do
      get "/matches", params: { status: "revisar" }, headers: auth
      expect(json[:matches].length).to eq 4
    end

    it "confirma 1 abono <-> 1 factura y baja el saldo" do
      m = match_for("1001")
      post "/matches/#{m.id}/confirm", headers: auth
      expect(response).to have_http_status(:ok)
      expect(json[:status]).to eq "confirmada"
      expect(Invoice.find_by(folio: "1001").saldo).to eq 0
      expect(AuditEvent.where(action: "match_confirmado").count).to eq 1
    end

    it "no confirma dos veces (409) ni toca el saldo de nuevo" do
      m = match_for("1001")
      2.times { post "/matches/#{m.id}/confirm", headers: auth }
      expect(response).to have_http_status(:conflict)
      expect(json[:error][:code]).to eq "not_pending"
      expect(Invoice.find_by(folio: "1001").saldo).to eq 0
    end

    it "no confirma pagos agrupados ni parciales: quedan para revisión manual" do
      %w[1004 1012].each do |folio|
        m = match_for(folio)
        expect(m.confirmable?).to be false
        post "/matches/#{m.id}/confirm", headers: auth
        expect(response).to have_http_status(:unprocessable_content)
        expect(json[:error][:code]).to eq "manual_review_required"
        expect(m.reload.status).not_to eq "confirmada"
      end
      expect(Invoice.find_by(folio: "1012").saldo).to eq 600_000
    end

    it "rechaza una propuesta y no la vuelve a proponer en la siguiente corrida" do
      m = match_for("1001")
      post "/matches/#{m.id}/reject", headers: auth
      expect(json[:status]).to eq "rechazada"
      post "/reconciliations", headers: auth
      expect(Match.joins(match_items: :invoice).where(invoices: { folio: "1001" }).pluck(:status)).to eq [ "rechazada" ]
    end

    it "volver a correr no pisa lo confirmado y recalcula lo pendiente" do
      post "/matches/#{match_for('1001').id}/confirm", headers: auth
      post "/reconciliations", headers: auth
      expect(Match.confirmada.count).to eq 1
      expect(Match.pendientes.count).to eq 9
    end

    it "devuelve 404 con el formato de error" do
      post "/matches/0/confirm", headers: auth
      expect(response).to have_http_status(:not_found)
      expect(json[:error]).to include(code: "not_found")
    end
  end

  describe "cobranza" do
    before do
      load_samples
      travel_to Time.zone.local(2026, 12, 7, 10)
    end
    after { travel_back }

    it "calcula la antigüedad en el servidor y deja fuera lo que podría estar pagado" do
      get "/collections", headers: auth
      expect(json[:hoy]).to eq "2026-12-07"
      folios = json[:clientes].flat_map { |c| c[:facturas].map { |f| f[:folio] } }
      expect(folios).to contain_exactly("1003", "1009")
      expect(json[:excluidas].length).to eq 12
    end

    it "pondera por tramo y explica la cuenta" do
      get "/collections", headers: auth
      c = json[:clientes].find { |x| x[:rut] == "77.678.900-3" }
      f = c[:facturas].first
      expect([ f[:dias], f[:tramo], f[:referencia] ]).to eq [ 16, "1-30", "F1009-K" ]
      expect(c[:puntaje]).to eq 1_428_001
      expect(c[:explicacion]).to eq "$1.428.000 × 1 (tramo 1-30) = $1.428.000, más 1 por cantidad de facturas vencidas"
    end

    it "una factura confirmada deja de cobrarse y el saldo parcial no existe sin confirmar" do
      post "/matches/#{match_for('1001').id}/confirm", headers: auth
      get "/collections", headers: auth
      expect(json[:excluidas].map { |e| e[:folio] }).not_to include("1001")
      expect(json[:clientes].flat_map { |c| c[:facturas].map { |f| f[:folio] } }).not_to include("1001")
    end
  end

  describe "informe y bitácora" do
    it "cuenta cargos y duplicados ignorados en vez de esconderlos" do
      csv = "fecha;glosa;monto\n2026-11-03;PAGO;-$5.000\n2026-11-04;TRANSF OK;$7.000\n"
      2.times { post "/imports/movements", params: csv, headers: csv_headers }
      get "/reports/summary", headers: auth
      expect(json).to include(abonos: 1, cargos_ignorados: 2, abonos_duplicados_ignorados: 1)
    end

    it "la bitácora no se puede editar ni borrar" do
      ev = AuditEvent.log("prueba")
      expect { ev.update!(action: "otra") }.to raise_error(ActiveRecord::ReadOnlyRecord)
      expect { ev.destroy }.to raise_error(ActiveRecord::ReadOnlyRecord)
    end
  end
end
