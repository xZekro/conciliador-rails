class ApplicationController < ActionController::API
  before_action :authenticate!

  rescue_from ActiveRecord::RecordNotFound do
    render_error(:not_found, "not_found", "no existe")
  end
  rescue_from DecideMatch::Error do |e|
    render_error(e.status, e.code, e.message)
  end
  rescue_from ArgumentError do |e|
    render_error(:unprocessable_content, "invalid_input", e.message)
  end

  private

  # Token de servicio en el encabezado Authorization: Bearer <API_TOKEN>. Sin API_TOKEN configurado
  # nadie entra (falla cerrado). Se compara en tiempo constante, sobre digests de igual largo.
  def authenticate!
    expected = ENV["API_TOKEN"].to_s
    given = request.authorization.to_s.delete_prefix("Bearer ")
    ok = expected.present? && ActiveSupport::SecurityUtils.secure_compare(Digest::SHA256.hexdigest(given), Digest::SHA256.hexdigest(expected))
    render_error(:unauthorized, "unauthorized", "falta o es inválido el token") unless ok
  end

  def render_error(status, code, message, details = {})
    render json: { error: { code: code, message: message, details: details } }, status: status
  end

  # El CSV llega como cuerpo text/csv o como archivo multipart `file`. Tope de 2 MB.
  def csv_text
    raw = params[:file].respond_to?(:read) ? params[:file].read : request.raw_post
    raise ArgumentError, "falta el CSV (cuerpo text/csv o campo file)" if raw.blank?
    raise ArgumentError, "el archivo supera 2 MB" if raw.bytesize > 2.megabytes
    raw
  end
end
