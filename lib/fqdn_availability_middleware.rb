# typed: false
# frozen_string_literal: true

class FqdnAvailabilityMiddleware
  def initialize(app)
    @app = app
  end

  public

  def call(env)
    request = ActionDispatch::Request.new(env)
    slot = FqdnAvailabilityRegistry.slot_for(request.host)
    return @app.call(env) if slot.nil? || available?(slot)

    message = I18n.t("errors.fqdn_availability.unavailable")
    json = request.accepts.first == Mime[:json]
    body = json ? { error: "fqdn_unavailable", surface: slot, message: message }.to_json : message
    headers = {
      "content-type" => json ? "application/json; charset=utf-8" : "text/plain; charset=utf-8",
      "cache-control" => "no-store",
      "retry-after" => "60",
    }
    [503, headers, request.head? ? [] : [body]]
  end

  private

  def available?(slot)
    Rails.application.executor.wrap do
      FeatureFlags.enabled?(FqdnAvailabilityRegistry.flag_name_for(slot))
    end
  rescue ActiveRecord::ActiveRecordError => e
    Rails.logger.error("FQDN availability flag store unavailable (slot: #{slot}, error: #{e.class})")
    false
  end
end
