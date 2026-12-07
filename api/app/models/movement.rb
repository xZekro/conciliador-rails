class Movement < ApplicationRecord
  belongs_to :bank_statement
  has_many :matches, dependent: :restrict_with_error

  validates :glosa, presence: true
  validates :monto, numericality: { only_integer: true, greater_than: 0 }

  # Abonos sin una conciliación confirmada: son los que el motor vuelve a mirar.
  scope :open, -> { where.not(id: Match.confirmada.select(:movement_id)) }

  def self.natural_key_for(fecha:, monto:, glosa:, referencia:, ocurrencia:)
    base = [ fecha.iso8601, monto, Conciliacion::Normalize.normalize_text(glosa), referencia.to_s.strip.upcase, ocurrencia ].join("|")
    Digest::SHA256.hexdigest(base)
  end
end
