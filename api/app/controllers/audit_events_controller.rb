class AuditEventsController < ApplicationController
  def index
    render json: { events: AuditEvent.order(id: :desc).limit(200).as_json(only: %i[id action subject_type subject_id payload created_at]) }
  end
end
