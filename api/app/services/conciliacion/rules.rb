module Conciliacion
  # Reglas de puntaje. Cada regla mira un pago contra un conjunto de facturas del mismo cliente
  # y devuelve una señal (puntos + razón en español) o nil. Agregar una señal es agregar una regla.
  module Rules
    Signal = Data.define(:points, :reason, :blocks_auto)
    Context = Data.define(:mov, :invs, :by_rut, :ruts, :nums, :refs, :kind, :diff)
    Scored = Data.define(:score, :reasons, :blocks_auto)

    module_function

    def clp(n) = "$#{n.abs.to_s.reverse.scan(/\d{1,3}/).join('.').reverse}"

    # Rachas de dígitos de la glosa, sin RUT ni referencias de pago y sin ceros a la izquierda.
    # Se comparan por igualdad de cadenas: el folio nunca se interpola en una regex.
    def glosa_numbers(glosa)
      Reference.strip_refs(Normalize.strip_ruts(glosa)).scan(/\d+/).map { |n| Normalize.norm_folio(n) }.to_set
    end

    # Folios que la glosa nombra, sueltos o dentro de una referencia de pago válida.
    def glosa_folios(glosa) = glosa_numbers(glosa) | Reference.find_refs(glosa)[:valid].to_set

    def context_for(mov, invs, by_rut, kind: invs.length > 1 ? :agrupado : :exacto, diff: 0)
      Context.new(mov: mov, invs: invs, by_rut: by_rut, ruts: Normalize.find_ruts(mov.glosa),
                  nums: glosa_numbers(mov.glosa), refs: Reference.find_refs(mov.glosa), kind: kind, diff: diff)
    end

    def folio?(inv) = !inv.folio.to_s.strip.empty?
    def nf(inv) = Normalize.norm_folio(inv.folio)

    RULES = [
      [ :monto, lambda do |c|
        case c.kind
        when :tolerancia then Signal.new(40, "diferencia de #{clp(c.diff)} (posible redondeo o UF)", true)
        when :parcial then Signal.new(30, "pago parcial: queda #{clp(c.diff)}", true)
        else
          c.invs.length > 1 ? Signal.new(40, "la suma de #{c.invs.length} facturas calza con el monto", false) : Signal.new(45, "monto exacto", false)
        end
      end ],
      [ :rut, ->(c) { c.ruts.include?(Normalize.clean_rut(c.invs[0].rut)) ? Signal.new(30, "RUT del cliente en la glosa", false) : nil } ],
      [ :folio, lambda do |c|
        hits = c.invs.select { |i| folio?(i) && c.nums.include?(nf(i)) }
        hits.empty? ? nil : Signal.new(c.invs.length > 1 ? 15 : 20, "folio #{hits.map(&:folio).join(', ')} en la glosa", false)
      end ],
      # La referencia de pago ("F1001-4") es la señal más fuerte: trae el folio y un dígito que detecta tipeos.
      [ :referencia, lambda do |c|
        hit = c.refs[:valid].find { |f| c.invs.any? { |i| folio?(i) && nf(i) == f } }
        hit ? Signal.new(50, "referencia de pago F#{hit}-#{Normalize.rut_dv(hit)}", false) : nil
      end ],
      # En contra: la glosa nombra el folio de OTRA factura abierta del mismo RUT (p. ej. 2001 vs 2002).
      [ :folio_contradictorio, lambda do |c|
        proposed = c.invs.map { |i| nf(i) }
        others = (c.by_rut[Normalize.clean_rut(c.invs[0].rut)] || []).select { |i| folio?(i) && !proposed.include?(nf(i)) && c.nums.include?(nf(i)) }
        others.empty? ? nil : Signal.new(-25, "la glosa refiere al folio #{others.map(&:folio).join(', ')}", true)
      end ],
      [ :referencia_ajena, lambda do |c|
        mine = c.invs.select { |i| folio?(i) }.map { |i| nf(i) }
        other = c.refs[:valid].reject { |f| mine.include?(f) }
        other.empty? ? nil : Signal.new(-30, "la referencia #{other.map { |f| "F#{f}-#{Normalize.rut_dv(f)}" }.join(', ')} corresponde a otra factura", true)
      end ],
      # Parece referencia pero el dígito no calza: no suma, y nada del abono se concilia solo.
      [ :referencia_invalida, lambda do |c|
        c.refs[:invalid].empty? ? nil : Signal.new(0, "referencia #{c.refs[:invalid].join(', ')} con dígito verificador inválido (¿error de tipeo?)", true)
      end ],
      [ :nombre, lambda do |c|
        sim = c.invs.map { |i| Normalize.name_similarity(c.mov.glosa, i.razon_social) }.max
        sim.positive? ? Signal.new((sim * 15).round(half: :up), "nombre coincide #{(sim * 100).round(half: :up)}%", false) : nil
      end ],
      [ :fecha, lambda do |c|
        d = Normalize.days_between(c.invs[0].emision, c.mov.fecha)
        d.between?(0, 90) ? Signal.new(5, nil, false) : Signal.new(0, "fecha fuera del rango esperado", false)
      end ]
    ].freeze

    def evaluate(ctx)
      pts = 0
      reasons = []
      blocks = false
      RULES.each do |(_id, rule)|
        s = rule.call(ctx) or next
        pts += s.points
        reasons << s.reason if s.reason
        blocks ||= s.blocks_auto
      end
      Scored.new(score: pts.clamp(0, 100), reasons: reasons, blocks_auto: blocks)
    end
  end
end
