require "rails_helper"

RSpec.describe Conciliacion::Matcher do
  def run(movs, invs, opts = Conciliacion::Options.defaults) = described_class.reconcile(movs, invs, opts)

  it "concilia solo un monto exacto con RUT y folio en la glosa" do
    r = run([ mv(1, "2026-11-01", "TEF 76.123.450-1 FACT 1001", 100_000) ], [ inv(10, "1001", "76.123.450-1", 100_000) ])
    m = r.matches.first
    expect([ m.kind, m.status, m.score ]).to eq [ :exacto, :auto, 100 ]
    expect(r.saldos[10]).to eq 0
  end

  it "ni siquiera propone un monto exacto sin ninguna otra señal" do
    r = run([ mv(1, "2026-11-01", "DEP EFECTIVO", 100_000) ], [ inv(10, "1001", "76.123.450-1", 100_000) ])
    expect(r.matches).to be_empty # 45 + 5 de fecha = 50 < 55: ni siquiera se propone
  end

  it "manda a revisar cuando dos facturas del mismo monto compiten (ambigüedad)" do
    r = run([ mv(1, "2026-11-01", "TRANSF 77.678.900-3", 100_000) ],
            [ inv(10, "1008", "77.678.900-3", 100_000), inv(11, "1009", "77.678.900-3", 100_000) ])
    expect(r.matches.first.status).to eq :revisar
    expect(r.matches.first.reasons.join).to include("ambigua")
  end

  it "una referencia con DV inválido nunca queda en auto" do
    r = run([ mv(1, "2026-11-01", "TEF 76.123.450-1 F1001-9", 100_000) ], [ inv(10, "1001", "76.123.450-1", 100_000) ])
    expect(r.matches.first.status).to eq :revisar
    expect(r.matches.first.reasons.join).to include("dígito verificador inválido")
  end

  it "resta cuando la glosa nombra otro folio del mismo cliente" do
    r = run([ mv(1, "2026-11-01", "TEF 76.123.450-1 FACT 2002", 100_000) ],
            [ inv(10, "2001", "76.123.450-1", 100_000), inv(11, "2002", "76.123.450-1", 100_001) ])
    expect(r.matches.first.status).to eq :revisar
  end

  describe "pagos agrupados" do
    it "propone la suma exacta solo para el cliente nombrado" do
      invs = [ inv(1, "1004", "79.456.780-8", 2_380_000), inv(2, "1005", "79.456.780-8", 595_000), inv(3, "1006", "79.456.780-8", 1_785_000),
              inv(4, "9001", "76.123.450-1", 595_000), inv(5, "9002", "76.123.450-1", 4_165_000) ]
      r = run([ mv(1, "2026-11-03", "TEF 79.456.780-8 FACT 1004 1005 1006", 4_760_000) ], invs)
      expect(r.matches.map { |m| [ m.kind, m.invoice_ids.sort ] }).to eq [ [ :agrupado, [ 1, 2, 3 ] ] ]
    end

    it "no combina facturas de un cliente que la glosa no nombra" do
      invs = [ inv(4, "9001", "76.123.450-1", 595_000), inv(5, "9002", "76.123.450-1", 4_165_000) ]
      expect(run([ mv(1, "2026-11-03", "TRANSF SIN DATOS", 4_760_000) ], invs).matches).to be_empty
    end

    it "respeta el tope de facturas por grupo" do
      invs = (1..7).map { |i| inv(i, (2000 + i).to_s, "76.123.450-1", 10_000) }
      expect(described_class.groups_summing(invs, 70_000, 6)).to be_empty
      expect(described_class.groups_summing(invs, 60_000, 6).length).to eq 7
    end
  end

  describe "pagos parciales" do
    it "exige RUT y folio en la glosa y bloquea 'auto'" do
      r = run([ mv(1, "2026-11-11", "ABONO 78.345.670-2 FACT 1012", 250_000) ], [ inv(10, "1012", "78.345.670-2", 600_000) ])
      m = r.matches.first
      expect([ m.kind, m.status, m.aplicado ]).to eq [ :parcial, :revisar, { 10 => 250_000 } ]
      expect(r.saldos[10]).to eq 350_000
    end

    it "no propone parcial si falta el folio" do
      expect(run([ mv(1, "2026-11-11", "ABONO 78.345.670-2", 250_000) ], [ inv(10, "1012", "78.345.670-2", 600_000) ]).matches).to be_empty
    end
  end

  describe "notas de crédito" do
    let(:factura) { inv(10, "1011", "77.234.560-7", 900_000, razon: "Transportes Pehuén Ltda") }

    it "descuentan del neto la factura que referencian" do
      nc = inv(11, "501", "77.234.560-7", 90_000, tipo: 61, ref: "1011")
      r = run([ mv(1, "2026-11-10", "TEF 77.234.560-7 PAGO FACT 1011", 810_000) ], [ factura, nc ])
      expect(r.matches.first.reasons.join).to include("neto de NC 501")
      expect(r.matches.first.status).to eq :auto
    end

    it "quedan sin aplicar si la referencia no identifica un único documento o no cabe" do
      nc = inv(11, "501", "77.234.560-7", 950_000, tipo: 61, ref: "1011")
      expect(described_class.net_invoices([ factura, nc ]).unapplied).to eq [ nc ]
      huerfana = inv(12, "502", "77.234.560-7", 1_000, tipo: 61, ref: "7777")
      expect(described_class.net_invoices([ factura, huerfana ]).unapplied).to eq [ huerfana ]
    end
  end

  it "es determinista: mismo input, mismo resultado" do
    movs = [ mv(1, "2026-11-01", "TEF 76.123.450-1 FACT 1001", 100_000), mv(2, "2026-11-02", "TEF 76.123.450-1 FACT 1002", 100_000) ]
    invs = [ inv(10, "1001", "76.123.450-1", 100_000), inv(11, "1002", "76.123.450-1", 100_000) ]
    expect(run(movs, invs)).to eq run(movs, invs)
  end
end
