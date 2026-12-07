require "date"

module Conciliacion
  # Funciones puras de limpieza: RUT, texto, montos y fechas. Port de normalize.ts.
  module Normalize
    STOP = %w[spa ltda sa eirl de del la el y e cia trans transf transferencia].freeze
    RUT_CANDIDATE = /(?<!\d)\d{1,2}\.?\d{3}\.?\d{3}-?[\dkK](?!\d)/

    module_function

    # "76.123.450-1" -> "761234501"
    def clean_rut(input) = input.to_s.gsub(/[^0-9kK]/, "").upcase

    # Dígito verificador (módulo 11): multiplica de derecha a izquierda por 2..7 cíclico.
    def rut_dv(body)
      sum = 0
      mul = 2
      body.to_s.each_char.reverse_each do |ch|
        sum += ch.to_i * mul
        mul = mul == 7 ? 2 : mul + 1
      end
      r = 11 - (sum % 11)
      r == 11 ? "0" : (r == 10 ? "K" : r.to_s)
    end

    def valid_rut?(input)
      r = clean_rut(input)
      return false if r.length < 2
      rut_dv(r[0...-1]) == r[-1]
    end

    # RUT válidos dentro de un texto. Un número pelado (sin puntos ni guion) solo cuenta si va
    # precedido de "RUT": si no, puede ser una cuenta u operación cuyo DV calza por azar (~1/11).
    def rut_hits(text)
      hits = []
      text.to_s.scan(RUT_CANDIDATE) do
        m = Regexp.last_match
        next unless valid_rut?(m[0])
        bare = !m[0].match?(/[.-]/)
        next if bare && !text[0...m.begin(0)].match?(/rut[\s:]*\z/i)
        hits << { start: m.begin(0), end: m.end(0), rut: clean_rut(m[0]) }
      end
      hits
    end

    def find_ruts(text) = rut_hits(text).map { |h| h[:rut] }.uniq

    def strip_ruts(text)
      out = +""
      pos = 0
      rut_hits(text).each do |h|
        out << text[pos...h[:start]] << " "
        pos = h[:end]
      end
      out << text[pos..].to_s
    end

    # Minúsculas, sin tildes ni signos.
    def normalize_text(str)
      str.to_s.unicode_normalize(:nfd).gsub(/\p{Mn}/, "").downcase.gsub(/[^a-z0-9]+/, " ").strip
    end

    def tokens(str) = normalize_text(str).split(" ").select { |t| t.length > 2 && !STOP.include?(t) }

    # Proporción de palabras de la razón social que aparecen en la glosa (0..1).
    def name_similarity(glosa, razon_social)
      want = tokens(razon_social)
      return 0.0 if want.empty?
      have = tokens(glosa)
      want.count { |t| have.include?(t) }.to_f / want.length
    end

    # Monto CLP entero. Nunca adivina: formato dudoso o decimales distintos de cero -> nil.
    def parse_clp(input)
      s = input.to_s.gsub(/[^0-9,.\-]/, "")
      neg = s.start_with?("-")
      body = neg ? s[1..] : s
      return nil if !body.match?(/\d/) || body.include?("-")

      dec = ""
      last_dot = body.rindex(".")
      last_comma = body.rindex(",")
      if last_dot && last_comma
        i = [ last_dot, last_comma ].max
        thousands = last_dot > last_comma ? "," : "."
        int = body[0...i].split(thousands, -1).join
        dec = body[(i + 1)..]
        return nil if int.match?(/[.,]/) || dec.match?(/[.,]/)
      elsif last_dot || last_comma
        sep = last_dot ? "." : ","
        parts = body.split(sep, -1)
        last = parts.last
        if parts.length > 2
          return nil unless parts[1..].all? { |g| g.length == 3 }
          int = parts.join
        elsif last.length == 3
          int = parts.join
        elsif last.length.between?(1, 2)
          int = parts[0]
          dec = last
        else
          return nil
        end
      else
        int = body
      end
      return nil if int == "" && dec == ""
      return nil if dec.match?(/[^0]/)
      n = (int == "" ? "0" : int).to_i
      neg ? -n : n
    end

    # aaaa-mm-dd, dd/mm/aaaa o dd-mm-aaaa -> Date; nil si no se reconoce o el día no existe (31/02).
    def parse_date(input)
      t = input.to_s.strip
      if (m = t.match(/\A(\d{4})-(\d{1,2})-(\d{1,2})\z/))
        y, mo, d = m[1], m[2], m[3]
      elsif (m = t.match(%r{\A(\d{1,2})[/-](\d{1,2})[/-](\d{4})\z}))
        d, mo, y = m[1], m[2], m[3]
      else
        return nil
      end
      Date.valid_date?(y.to_i, mo.to_i, d.to_i) ? Date.new(y.to_i, mo.to_i, d.to_i) : nil
    end

    # Folio sin ceros a la izquierda ("001001" -> "1001").
    def norm_folio(str) = str.to_s.strip.sub(/\A0+(?=\d)/, "")

    def days_between(a, b) = (b - a).to_i
  end
end
