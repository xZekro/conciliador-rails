module Conciliacion
  # Cobranza: antigüedad de la deuda calculada en el servidor (el cliente no manda "hoy" ni los tramos).
  # Conservador: si un abono podría haber pagado una factura (propuesta por revisar) esa factura NO se
  # cobra todavía, para no reclamarle a quien ya pagó.
  module Collections
    TRAMOS = [ "por vencer", "1-30", "31-60", "61-90", ">90" ].freeze
    PESO = { "por vencer" => 0, "1-30" => 1, "31-60" => 2, "61-90" => 3, ">90" => 4 }.freeze

    Item = Data.define(:invoice_id, :folio, :vencimiento, :saldo, :dias, :tramo, :referencia)
    Client = Data.define(:rut, :razon_social, :facturas, :total_saldo, :total_vencido, :ponderado, :vencidas, :puntaje, :explicacion)
    Excluded = Data.define(:invoice_id, :folio, :rut, :razon_social, :motivo)
    Report = Data.define(:clientes, :excluidas)

    module_function

    # Días de atraso -> tramo. "por vencer" incluye el día del vencimiento.
    def tramo_de(dias)
      return "por vencer" if dias <= 0
      return "1-30" if dias <= 30
      return "31-60" if dias <= 60
      dias <= 90 ? "61-90" : ">90"
    end

    # invoices: Conciliacion::Invoice; saldos: id -> pendiente tras aplicar los pagos confirmados;
    # dudosas: id -> motivo (factura con un pago en revisión); hoy: Date entregado por quien llama.
    def build(invoices:, saldos:, dudosas:, hoy:)
      por_cliente = {}
      excluidas = []
      invoices.each do |inv|
        next if inv.tipo_dte == 61
        pendiente = saldos.fetch(inv.id, inv.saldo)
        if (motivo = dudosas[inv.id])
          excluidas << Excluded.new(inv.id, inv.folio, inv.rut, inv.razon_social, motivo)
          next
        end
        next if pendiente <= 0
        dias = Normalize.days_between(inv.vencimiento, hoy)
        (por_cliente[Normalize.clean_rut(inv.rut)] ||= { razon: inv.razon_social, facturas: [] })[:facturas] <<
          Item.new(inv.id, inv.folio, inv.vencimiento, pendiente, dias, tramo_de(dias), Reference.payment_ref(Normalize.norm_folio(inv.folio)))
      end

      clientes = por_cliente.map do |rut, c|
        fs = c[:facturas].sort_by { |f| [ f.vencimiento, f.folio.to_i ] }
        venc = fs.select { |f| f.dias.positive? }
        ponderado = venc.sum { |f| f.saldo * PESO[f.tramo] }
        partes = TRAMOS.select { |t| PESO[t].positive? }.filter_map do |t|
          suma = venc.select { |f| f.tramo == t }.sum(&:saldo)
          "#{Rules.clp(suma)} × #{PESO[t]} (tramo #{t})" if suma.positive?
        end
        expl = venc.empty? ? "" : "#{partes.join(' + ')} = #{Rules.clp(ponderado)}, más #{venc.length} por cantidad de facturas vencidas"
        [ rut, Client.new(format_rut(rut), c[:razon], fs, fs.sum(&:saldo), venc.sum(&:saldo), ponderado, venc.length, ponderado + venc.length, expl) ]
      end
      ordenados = clientes.sort_by { |rut, c| [ -c.puntaje, rut ] }.map(&:last)
      Report.new(clientes: ordenados, excluidas: excluidas.sort_by { |e| [ Normalize.clean_rut(e.rut), e.folio.to_i ] })
    end

    def format_rut(clean) = "#{clean[0...-1].reverse.scan(/\d{1,3}/).join('.').reverse}-#{clean[-1]}"
  end
end
