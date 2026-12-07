require "rails_helper"

# Paridad con el núcleo TypeScript del conciliador original: mismos CSV de ejemplo, mismos resultados.
# spec/fixtures/ts_parity.json se generó corriendo reconcile() del proyecto TS sobre esos CSV.
RSpec.describe "Paridad con el núcleo TypeScript" do
  let(:expected) { JSON.parse(File.read(Rails.root.join("spec/fixtures/ts_parity.json"))) }
  let(:movs) do
    Conciliacion::CsvImport.movements(fixture_csv("cartola")).rows.each_with_index.map { |r, i| Conciliacion::Movement.new(id: i, **r.slice(:fecha, :glosa, :monto)) }
  end
  let(:invs) do
    Conciliacion::CsvImport.invoices(fixture_csv("facturas")).rows.each_with_index.map do |r, i|
      Conciliacion::Invoice.new(id: i, **r.except(:rut), rut: r[:rut], saldo: r[:saldo])
    end
  end
  let(:result) { Conciliacion::Matcher.reconcile(movs, invs) }
  let(:by_folio) { invs.to_h { |i| [ i.id, i.folio ] } }
  let(:mov_key) { movs.to_h { |m| [ m.id, "#{m.fecha.iso8601}|#{m.monto}" ] } }

  it "propone los mismos calces con el mismo tipo, puntaje y estado" do
    got = result.matches.map { |m| { "mov" => mov_key[m.movement_id], "folios" => m.invoice_ids.map { |i| by_folio[i] }, "kind" => m.kind.to_s, "score" => m.score, "status" => m.status.to_s } }
    want = expected["matches"].map { |m| m.slice("mov", "folios", "kind", "score", "status") }
    expect(got).to eq want
  end

  it "da las mismas razones en español" do
    expect(result.matches.map(&:reasons)).to eq expected["matches"].map { |m| m["reasons"] }
  end

  it "deja sin calzar los mismos abonos y facturas, con los mismos saldos" do
    expect(result.unmatched_movements.map { |m| mov_key[m.id] }).to eq expected["unmatchedMovements"]
    expect(result.unmatched_invoices.map { |i| i.folio }).to eq expected["unmatchedInvoices"]
    expect(result.saldos.transform_keys { |id| by_folio[id] }).to eq expected["saldos"]
  end
end
