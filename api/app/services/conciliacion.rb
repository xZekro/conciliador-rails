# Espacio de nombres del motor y los tipos de datos que comparte (Ruby puro, sin base de datos).
module Conciliacion
  # Datos de entrada del motor. El motor es Ruby puro: no toca la base de datos, así se prueba sin ella.
  # `id` es una clave opaca (en la app, el id del registro). Los montos son pesos enteros.
  Movement = Data.define(:id, :fecha, :glosa, :monto)
  Invoice = Data.define(:id, :folio, :rut, :razon_social, :monto, :emision, :vencimiento, :tipo_dte, :saldo, :folio_referencia) do
    def initialize(folio_referencia: nil, **rest) = super(folio_referencia: folio_referencia, **rest)
  end

  Candidate = Data.define(:movement, :invoices, :kind, :aplicado, :score, :reasons, :blocks_auto)
  Match = Data.define(:movement_id, :invoice_ids, :kind, :aplicado, :score, :status, :reasons)
  Result = Data.define(:matches, :unmatched_movements, :unmatched_invoices, :saldos, :nc_sin_aplicar)

  Options = Data.define(:auto_threshold, :min_threshold, :max_group, :tolerancia) do
    def self.defaults = new(auto_threshold: 80, min_threshold: 55, max_group: 6, tolerancia: 0)
  end
end
