class MatchItem < ApplicationRecord
  belongs_to :match
  belongs_to :invoice
end
