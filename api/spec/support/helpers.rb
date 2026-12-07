module Helpers
  def fixture_csv(name) = File.read(Rails.root.join("spec/fixtures/#{name}.csv"))

  def auth = { "Authorization" => "Bearer test-token" }

  def csv_headers = auth.merge("CONTENT_TYPE" => "text/csv")

  def json = JSON.parse(response.body, symbolize_names: true)

  def mv(id, fecha, glosa, monto) = Conciliacion::Movement.new(id: id, fecha: Date.iso8601(fecha), glosa: glosa, monto: monto)

  def inv(id, folio, rut, monto, razon: "Cliente SpA", emision: "2026-10-01", venc: "2026-10-31", tipo: 33, saldo: nil, ref: nil)
    Conciliacion::Invoice.new(id: id, folio: folio, rut: rut, razon_social: razon, monto: monto, emision: Date.iso8601(emision),
                              vencimiento: Date.iso8601(venc), tipo_dte: tipo, saldo: saldo || monto, folio_referencia: ref)
  end
end
