require "rails_helper"

RSpec.describe Importer do
  let(:cartola) { "fecha;glosa;monto\n2026-11-03;TEF 79.456.780-8 FACT 1004;$4.760.000\n2026-11-04;TRANSF CLINICA SONRISA;$357.000\n" }

  it "guarda abonos y deja la bitácora" do
    r = described_class.movements(cartola)
    expect([ r.new_count, r.duplicate_count ]).to eq [ 2, 0 ]
    expect(Movement.pluck(:monto)).to contain_exactly(4_760_000, 357_000)
    expect(AuditEvent.pluck(:action)).to include("cartola_importada")
  end

  it "ignora los abonos repetidos cuando dos cartolas se traslapan" do
    described_class.movements(cartola)
    solapada = cartola + "2026-11-05;TRANSF NUEVA;$10.000\n"
    r = described_class.movements(solapada)
    expect([ r.new_count, r.duplicate_count ]).to eq [ 1, 2 ]
    expect(Movement.count).to eq 3
  end

  it "reconoce el mismo abono aunque cambie el formato de la glosa o el monto" do
    described_class.movements("fecha;glosa;monto\n2026-11-03;TEF 79.456.780-8  FACT 1004;$4.760.000\n")
    r = described_class.movements("fecha,glosa,monto\n03/11/2026,tef 79.456.780-8 fact 1004,4760000\n")
    expect(r.duplicate_count).to eq 1
  end

  it "conserva dos pagos idénticos del mismo archivo, pero no los repite al reimportar" do
    dos = "fecha;glosa;monto\n2026-11-03;TRANSF X;$5.000\n2026-11-03;TRANSF X;$5.000\n"
    expect(described_class.movements(dos).new_count).to eq 2
    expect(described_class.movements(dos).duplicate_count).to eq 2
    expect(Movement.count).to eq 2
  end

  it "ignora los cargos, los cuenta y no los trata como error" do
    r = described_class.movements("fecha;glosa;monto\n2026-11-03;PAGO PROVEEDOR;-$5.000\n2026-11-04;COMISION;0\n2026-11-05;TRANSF OK;$7.000\n")
    expect([ r.new_count, r.cargos_ignored, r.errors ]).to eq [ 1, 2, [] ]
    expect(r.statement.cargos_ignored).to eq 2
  end

  it "informa filas malas con su número sin perder las buenas" do
    r = described_class.movements("fecha;glosa;monto\n31/02/2026;TRANSF;$1.000\n2026-11-05;TRANSF OK;$1.5\n2026-11-06;OK;$3.000\n")
    expect(r.new_count).to eq 1
    expect(r.errors.map { |e| e[:row] }).to eq [ 2, 3 ]
  end

  describe "facturas" do
    let(:facturas) { fixture_csv("facturas") }

    it "importa las del ejemplo, con RUT limpio y folio sin ceros" do
      r = described_class.invoices(facturas)
      expect([ r.new_count, r.errors ]).to eq [ 15, [] ]
      expect(Invoice.find_by(folio: "1001").rut).to eq "761234501"
    end

    it "no duplica ni pisa documentos que ya existen" do
      described_class.invoices(facturas)
      Invoice.find_by(folio: "1001").update!(saldo: 0)
      r = described_class.invoices(facturas)
      expect([ r.new_count, r.duplicate_count ]).to eq [ 0, 15 ]
      expect(Invoice.find_by(folio: "1001").saldo).to eq 0
    end

    it "rechaza RUT inválido, saldo mayor al monto y duplicados dentro del archivo" do
      csv = "folio;rut;razon_social;monto;emision;vencimiento;tipo_dte;saldo\n" \
            "1;76.123.450-2;A;1000;2026-10-01;2026-10-31;33;\n" \
            "2;76.123.450-1;A;1000;2026-10-01;2026-10-31;33;2000\n" \
            "3;76.123.450-1;A;1000;2026-10-01;2026-10-31;33;\n" \
            "03;76.123.450-1;A;1000;2026-10-01;2026-10-31;33;\n"
      r = described_class.invoices(csv)
      expect(r.new_count).to eq 1
      expect(r.errors.map { |e| e[:row] }).to eq [ 2, 3, 5 ]
      expect(r.errors.last[:reason]).to include("duplicado")
    end
  end

  it "pide las columnas obligatorias" do
    r = described_class.movements("a;b\n1;2\n")
    expect(r.errors.map { |e| e[:reason] }.join).to include("fecha").and include("glosa")
  end
end
