# frozen_string_literal: true

module BrowserCeremonyHistoryCheck
  extend ActiveSupport::Concern

  private

  def ceremony_history_check?
    request.head? && request.headers.key?(BrowserCeremonyHistoryValue::HEADER)
  end

  def verify_ceremony_history
    request.session_options[:skip] = true
    return head(:gone) unless request.headers["Sec-Fetch-Site"] == "same-origin" && request.query_string.empty?

    actual = request.headers[BrowserCeremonyHistoryValue::HEADER]
    head BrowserCeremonyHistoryValue.matches?(actual, yield) ? :no_content : :gone
  rescue BaseAuthAdmissionCoordinator::Denied, ActiveRecord::RecordNotFound
    head :gone
  rescue ActiveRecord::ActiveRecordError
    head :service_unavailable
  end

  def verify_auth_ceremony_history(surface)
    verify_ceremony_history { BrowserCeremonyHistoryValue.auth(surface:, session:, cookies:) }
  end
end
