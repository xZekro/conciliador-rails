class BankStatement < ApplicationRecord
  has_many :movements, dependent: :restrict_with_error
end
