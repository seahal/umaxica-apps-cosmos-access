# frozen_string_literal: true

# A fingerprint of the page's server-side state. It cannot admit a browser to a ceremony.
module BrowserCeremonyHistoryValue
  HEADER = "X-Cosmos-Ceremony-History".freeze
  AUTH_MODELS = { app: ClientAuthCeremonySession, org: OperatorAuthCeremonySession }.freeze
  SESSION_KEYS = [
    BaseFapiAuthAdmission::SESSION_KEY, BaseFapiAuthAdmission::REGISTRATION_SIGN_IN_KEY,
    BaseAppEmailRegistrationSession::SESSION_KEY, "base_app_email_sign_in",
  ].freeze

  module_function

  def auth(surface:, session:, cookies:)
    reference = session[BaseFapiAuthAdmission::SESSION_KEY]
    return unless reference.is_a?(String) && AuthAdmissionBinding::REFERENCE_PATTERN.match?(reference)

    prefix = JitSessionCookieConfig.force_secure? ? "__Host-" : ""
    sid = cookies["#{prefix}auth_sid"]
    return unless sid.is_a?(String) && sid.present?

    binding = BaseAuthAdmissionCoordinator.find_admission_binding!(surface: surface.to_s, reference:)
    return unless binding.redeemed? && binding.purpose == "authentication_handoff" &&
      AdmissionCurfewValue.for(binding).within?

    ceremony = AUTH_MODELS.fetch(surface).find_active_by_raw_sid(sid)
    return unless ceremony&.status_id == AuthCeremonySession::STATUS_ADMITTED &&
      ceremony.id == binding.admitted_auth_ceremony_session_id &&
      ceremony.authorization_transaction_ref == binding.authorization_transaction.transaction_id

    current = ["auth", surface, binding.id, ceremony.id, ceremony.updated_at, session.to_hash.slice(*SESSION_KEYS)]
    current << app_sign_flow_versions(binding) if surface == :app
    fingerprint(current)
  rescue BaseAuthAdmissionCoordinator::Denied, ActiveRecord::RecordNotFound
    nil
  end

  def app_sign_flow_versions(binding)
    [
      binding.sign_in_flows.order(:id).pluck(:public_id, :state_id, :step_version),
      binding.sign_up_flows.order(:id).pluck(:public_id, :status_id, :checkpoint_version),
    ]
  end
  private_class_method :app_sign_flow_versions

  def visa(transaction:, binding:)
    OpBaseAppRecord.connected_to(role: :writing) do
      resolution = ClientOidcSessionResolution.find_by(
        transaction_id: transaction.id, admission_binding_id: binding.id, status: "pending",
        result_generation: transaction.result_generation,
      )
      next unless resolution && resolution.expires_at > ClientOidcSessionResolution.database_now

      fingerprint(
        [
          "visa", transaction.id, binding.id, resolution.id, resolution.result_generation, resolution.expires_at,
        ],
      )
    end
  end

  def matches?(given, expected)
    expected && given.is_a?(String) && given.bytesize == 64 &&
      ActiveSupport::SecurityUtils.secure_compare(given, expected)
  end

  def fingerprint(values)
    key = Rails.application.key_generator.generate_key("browser ceremony history", 32)
    OpenSSL::HMAC.hexdigest("SHA256", key, JSON.generate(values))
  end
  private_class_method :fingerprint
end
