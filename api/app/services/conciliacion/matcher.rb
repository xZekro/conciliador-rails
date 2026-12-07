module Conciliacion
  # Motor de conciliación: notas de crédito -> candidatos -> asignación. Port de reconcile.ts.
  # Los abonos son entradas ya validadas; todo es determinista (mismo input, mismo resultado).
  module Matcher
    # Dos propuestas del mismo abono a menos de estos puntos se consideran ambiguas.
    AMBIGUITY_GAP = 5
    GROUP_NODE_BUDGET = 50_000
    GROUP_LIMIT = 200

    Netted = Data.define(:open, :netos, :notes, :unapplied)

    module_function

    # Descuenta las NC (tipo 61) del documento que referencian (mismo RUT y folio_referencia).
    # Una NC se aplica solo si identifica un único documento y cabe en su saldo; si no, queda "sin aplicar".
    def net_invoices(invoices)
      docs = invoices.reject { |i| i.tipo_dte == 61 }
      key = ->(rut, folio) { "#{Normalize.clean_rut(rut)}|#{Normalize.norm_folio(folio)}" }
      by_key = docs.group_by { |d| key.(d.rut, d.folio) }
      netos = docs.to_h { |d| [ d.id, d.saldo ] }
      credits = Hash.new { |h, k| h[k] = [] }
      unapplied = []
      invoices.select { |i| i.tipo_dte == 61 }.each do |nc|
        next if nc.saldo <= 0
        targets = nc.folio_referencia ? (by_key[key.(nc.rut, nc.folio_referencia)] || []) : []
        target = targets.length == 1 ? targets.first : nil
        if target.nil? || netos[target.id] < nc.saldo
          unapplied << nc
          next
        end
        netos[target.id] -= nc.saldo
        credits[target.id] << nc
      end
      notes = credits.transform_values { |ncs| "neto de " + ncs.map { |n| "NC #{n.folio} (#{Rules.clp(n.saldo)})" }.join(" y ") }
      open = docs.select { |d| netos[d.id].positive? }.map { |d| d.with(monto: netos[d.id], saldo: netos[d.id]) }
      Netted.new(open: open, netos: netos, notes: notes, unapplied: unapplied)
    end

    # Subconjuntos de 2..max facturas cuya suma es exactamente target. Poda por orden descendente y
    # por cota (ni tomando las mayores restantes se alcanzaría), con presupuesto de nodos.
    def groups_summing(items, target, max)
      xs = items.select { |i| i.monto.positive? && i.monto < target }.sort_by { |i| -i.monto }
      pre = xs.each_with_object([ 0 ]) { |x, a| a << a.last + x.monto }
      out = []
      budget = GROUP_NODE_BUDGET
      cur = []
      walk = lambda do |start, sum|
        return if out.length >= GROUP_LIMIT
        budget -= 1
        return if budget.negative?
        if sum == target
          out << cur.dup if cur.length >= 2
          return
        end
        return if cur.length == max
        take = [ max - cur.length, xs.length - start ].min
        return if sum + pre[start + take] - pre[start] < target
        (start...xs.length).each do |i|
          s = sum + xs[i].monto
          next if s > target
          cur.push(xs[i])
          walk.(i + 1, s)
          cur.pop
        end
      end
      walk.(0, 0)
      out
    end

    # Paso caro: todas las propuestas con puntaje >= min_threshold.
    def candidates(movements, invoices, opts = Options.defaults)
      netted = net_invoices(invoices)
      open = netted.open
      by_rut = Hash.new { |h, k| h[k] = [] }
      by_amount = Hash.new { |h, k| h[k] = [] }
      by_folio = Hash.new { |h, k| h[k] = [] }
      order = {}
      open.each_with_index do |inv, idx|
        by_rut[Normalize.clean_rut(inv.rut)] << inv
        by_amount[inv.monto] << inv
        by_folio[Normalize.norm_folio(inv.folio)] << inv unless inv.folio.to_s.strip.empty?
        order[inv.id] = idx
      end
      applied = ->(invs) { invs.to_h { |i| [ i.id, i.monto ] } }

      out = []
      add = lambda do |mov, invs, kind, diff, aplicado|
        s = Rules.evaluate(Rules.context_for(mov, invs, by_rut, kind: kind, diff: diff))
        extra = invs.filter_map { |i| netted.notes[i.id] }
        next if s.score < opts.min_threshold
        out << Candidate.new(movement: mov, invoices: invs, kind: kind, aplicado: aplicado,
                             score: s.score, reasons: s.reasons + extra, blocks_auto: s.blocks_auto)
      end

      movements.each do |mov|
        by_amount[mov.monto].each { |inv| add.(mov, [ inv ], :exacto, 0, applied.([ inv ])) }
        (1..opts.tolerancia).each do |d|
          (by_amount[mov.monto + d] + by_amount[mov.monto - d]).each do |inv|
            add.(mov, [ inv ], :tolerancia, mov.monto - inv.monto, applied.([ inv ]))
          end
        end

        glosa_ruts = Normalize.find_ruts(mov.glosa).to_set
        nums = Rules.glosa_folios(mov.glosa)
        # Parcial: abono menor que el neto y la glosa trae el RUT del cliente Y el folio de la factura.
        nums.each do |n|
          by_folio[n].each do |inv|
            next unless glosa_ruts.include?(Normalize.clean_rut(inv.rut)) && mov.monto < inv.monto
            add.(mov, [ inv ], :parcial, mov.monto - inv.monto, { inv.id => mov.monto })
          end
        end

        # Agrupado: solo clientes que la glosa nombra por RUT o por el folio de alguna de sus facturas.
        ruts = glosa_ruts.dup
        nums.each { |n| by_folio[n].each { |inv| ruts << Normalize.clean_rut(inv.rut) } }
        ruts.each do |rut|
          group = by_rut.fetch(rut, nil)
          next if group.nil? || group.length < 2
          groups_summing(group, mov.monto, opts.max_group).each do |sub|
            sub = sub.sort_by { |i| order[i.id] }
            add.(mov, sub, :agrupado, 0, applied.(sub))
          end
        end
      end
      out
    end

    # Paso barato: asignación voraz por puntaje y estados. Ambigüedad: otro candidato del mismo abono a
    # menos de AMBIGUITY_GAP puntos cuyas facturas no estén ya tomadas por un pago automático.
    def assign(cands, movements, invoices, opts = Options.defaults)
      sorted = cands.each_with_index.sort_by { |c, i| [ -c.score, c.invoices.length, i ] }.map(&:first)
      by_mov = sorted.group_by { |c| c.movement.id }
      used_mov = Set.new
      used_inv = Set.new
      used_auto = Set.new
      matches = []
      sorted.each do |c|
        next if used_mov.include?(c.movement.id) || c.invoices.any? { |i| used_inv.include?(i.id) }
        rival = by_mov[c.movement.id].find do |x|
          !x.equal?(c) && (x.score - c.score).abs < AMBIGUITY_GAP &&
            x.invoices.any? { |i| !c.invoices.include?(i) } &&
            x.invoices.none? { |i| used_auto.include?(i.id) }
        end
        status = c.score >= opts.auto_threshold && rival.nil? && !c.blocks_auto ? :auto : :revisar
        used_mov << c.movement.id
        c.invoices.each { |i| used_inv << i.id }
        c.invoices.each { |i| used_auto << i.id } if status == :auto
        reasons = rival ? c.reasons + [ "ambigua: también calza el folio #{rival.invoices.map(&:folio).join(', ')} (#{rival.score} pts vs #{c.score})" ] : c.reasons
        matches << Match.new(movement_id: c.movement.id, invoice_ids: c.invoices.map(&:id), kind: c.kind,
                             aplicado: c.aplicado, score: c.score, status: status, reasons: reasons)
      end

      netted = net_invoices(invoices)
      saldos = netted.netos.dup
      matches.each { |m| m.aplicado.each { |id, v| saldos[id] -= v } }
      Result.new(
        matches: matches,
        unmatched_movements: movements.reject { |m| used_mov.include?(m.id) },
        unmatched_invoices: invoices.select { |i| i.tipo_dte != 61 && netted.netos[i.id].positive? && !used_inv.include?(i.id) },
        saldos: saldos,
        nc_sin_aplicar: netted.unapplied
      )
    end

    def reconcile(movements, invoices, opts = Options.defaults)
      assign(candidates(movements, invoices, opts), movements, invoices, opts)
    end
  end
end
