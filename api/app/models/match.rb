class Match < ApplicationRecord
  KINDS = %w[exacto agrupado parcial tolerancia].freeze
  STATUSES = %w[sugerida revisar confirmada rechazada].freeze
  PENDING = %w[sugerida revisar].freeze

  belongs_to :movement
  has_many :match_items, dependent: :destroy
  has_many :invoices, through: :match_items

  validates :kind, inclusion: { in: KINDS }
  validates :status, inclusion: { in: STATUSES }

  scope :confirmada, -> { where(status: "confirmada") }
  scope :pendientes, -> { where(status: PENDING) }

  # Solo 1 abono <-> 1 factura por el monto completo se confirma por API. Los pagos parciales, agrupados
  # o con diferencia son sugerencias: mueven plata de forma ambigua y los resuelve una persona fuera del MVP.
  def confirmable?
    kind == "exacto" && match_items.size == 1 && match_items.first.aplicado == movement.monto
  end
end
