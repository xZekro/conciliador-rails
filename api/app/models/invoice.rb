class Invoice < ApplicationRecord
  has_many :match_items, dependent: :restrict_with_error

  validates :folio, :rut, :razon_social, presence: true
  validates :tipo_dte, inclusion: { in: [ 33, 34, 61 ] }
  validates :monto, numericality: { only_integer: true, greater_than: 0 }
  validates :saldo, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validate :saldo_no_supera_monto

  # Facturas y NC con algo pendiente. Las NC se necesitan para descontar el neto aunque no se cobren.
  scope :abiertas, -> { where("saldo > 0") }

  private

  def saldo_no_supera_monto
    errors.add(:saldo, "no puede superar el monto") if saldo && monto && saldo > monto
  end
end
