module Conciliacion
  # Referencia de pago "F<folio>-<DV>": el DV (módulo 11) detecta errores de tipeo en el folio.
  module Reference
    REF = /(?<![A-Za-z0-9])[Ff]\s?(\d{1,9})[-\s]([\dKk])(?![\dA-Za-z])/

    module_function

    def payment_ref(folio) = "F#{folio}-#{Normalize.rut_dv(folio.to_s)}"

    # Referencias de la glosa (sin considerar RUTs): válidas (DV calza) e inválidas (parece referencia, DV no).
    def find_refs(glosa)
      text = Normalize.strip_ruts(glosa.to_s)
      valid = []
      invalid = []
      text.scan(REF) do
        folio, dv = Regexp.last_match[1], Regexp.last_match[2].upcase
        if Normalize.rut_dv(folio) == dv
          valid << Normalize.norm_folio(folio)
        else
          invalid << "F#{folio}-#{dv}"
        end
      end
      { valid: valid.uniq, invalid: invalid.uniq }
    end

    def strip_refs(text) = text.to_s.gsub(REF, " ")
  end
end
