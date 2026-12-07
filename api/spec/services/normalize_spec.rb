require "rails_helper"

RSpec.describe Conciliacion::Normalize do
  subject(:n) { described_class }

  it "valida el RUT con módulo 11" do
    expect(n.valid_rut?("76.123.450-1")).to be true
    expect(n.valid_rut?("76.123.450-2")).to be false
    expect(n.rut_dv("12345678")).to eq "5"
  end

  it "solo toma un RUT pelado si va precedido de la palabra RUT" do
    expect(n.find_ruts("TRANSF 761234501 OP")).to be_empty
    expect(n.find_ruts("TRANSF RUT 761234501")).to eq [ "761234501" ]
    expect(n.find_ruts("TEF 76.123.450-1 FACT 1001")).to eq [ "761234501" ]
  end

  it "quita los RUT de la glosa para que sus dígitos no cuenten como folio" do
    expect(n.strip_ruts("TEF 79.456.780-8 FACT 456").scan(/\d+/)).to eq [ "456" ]
  end

  describe ".parse_clp" do
    it { expect(n.parse_clp("$1.190.000")).to eq 1_190_000 }
    it { expect(n.parse_clp("1190000")).to eq 1_190_000 }
    it { expect(n.parse_clp("1.234.567,00")).to eq 1_234_567 }
    it { expect(n.parse_clp("1,190,000")).to eq 1_190_000 }
    it { expect(n.parse_clp("-1.000")).to eq(-1000) }
    it("no adivina decimales") { expect(n.parse_clp("1.190,50")).to be_nil }
    it("rechaza basura") { expect(n.parse_clp("abc")).to be_nil }
    it("rechaza separadores mal puestos") { expect(n.parse_clp("1.19.000")).to be_nil }
  end

  describe ".parse_date" do
    it { expect(n.parse_date("2026-11-03")).to eq Date.new(2026, 11, 3) }
    it { expect(n.parse_date("03/11/2026")).to eq Date.new(2026, 11, 3) }
    it { expect(n.parse_date("03-11-2026")).to eq Date.new(2026, 11, 3) }
    it("rechaza días que no existen") { expect(n.parse_date("31/02/2026")).to be_nil }
  end

  it "mide la similitud de nombre por palabras de la razón social" do
    expect(n.name_similarity("TRANSF FERRETERIA LOS ANDES", "Ferretería Los Andes SpA")).to eq 1.0
    expect(n.name_similarity("TRANSF OTRO", "Ferretería Los Andes SpA")).to eq 0.0
  end
end

RSpec.describe Conciliacion::Reference do
  it "arma y reconoce la referencia de pago con su dígito verificador" do
    expect(described_class.payment_ref("1014")).to eq "F1014-6"
    expect(described_class.find_refs("TRANSF F1014-6")).to eq({ valid: [ "1014" ], invalid: [] })
  end

  it "marca como inválida la referencia con DV que no calza" do
    expect(described_class.find_refs("TRANSF F1014-5")).to eq({ valid: [], invalid: [ "F1014-5" ] })
  end

  it "no confunde 'TEF 1001 4' con una referencia" do
    expect(described_class.find_refs("TEF 1001 4")).to eq({ valid: [], invalid: [] })
  end
end
