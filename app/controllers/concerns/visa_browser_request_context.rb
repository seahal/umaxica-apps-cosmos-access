# frozen_string_literal: true

# Pure request presentation context. The includer explicitly registers its callbacks and
# supplies request, params and redirect_to. No persisted Preference or actor is loaded.
module VisaBrowserRequestContext
  extend ActiveSupport::Concern

  include ::DisplaySnapshotPresentation

  private

  def with_visa_request_locale(&)
    with_display_snapshot_presentation(&)
  end

  def display_snapshot_realm
    self.class.base_admission_surface_name
  end

  def normalize_visa_browser_region!
    return if request.format.json?

    query = request.query_parameters.dup
    if query.key?("lx") && (!query["lx"].is_a?(String) || %w(en ja).exclude?(query["lx"].downcase))
      query.delete("lx")
    end
    normalized = RequestContextContract.normalize(:ri, params[:ri])
    if RequestContextContract.allowed_regions.include?(normalized)
      return unless (request.get? || request.head?) && query != request.query_parameters
    else
      return unless request.get? || request.head? || params[:ri].present?

      query["ri"] = display_snapshot_values.fetch("region")
    end
    target = "#{request.path}?#{query.to_query}"
    redirect_to(target, allow_other_host: false, status: (request.get? || request.head?) ? :found : :see_other)
  end
end
