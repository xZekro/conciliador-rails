# Bitácora de solo agregar: una vez escrita, no se modifica ni se borra.
class AuditEvent < ApplicationRecord
  before_update { raise ActiveRecord::ReadOnlyRecord, "la bitácora es de solo agregar" }
  before_destroy { raise ActiveRecord::ReadOnlyRecord, "la bitácora es de solo agregar" }

  def self.log(action, subject = nil, payload = {})
    create!(action: action, subject_type: subject&.class&.name, subject_id: subject&.id, payload: payload, created_at: Time.current)
  end
end
