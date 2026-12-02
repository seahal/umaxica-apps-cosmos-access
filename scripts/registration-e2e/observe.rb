# frozen_string_literal: true

# Outputs only a test OTP to the browser harness's private pipe, or a constant
# issuance observation. Never run against a development or deployed database.
action, input = STDIN.read.split("\n", 2).map(&:strip)
email_run = %w(email_otp root_email cancel_email).include?(action)
rails_mode = email_run ? "development" : "test"
abort "Registration observation requires its isolated Rails mode" unless
  ENV.fetch("RAILS_ENV") == rails_mode && ENV.fetch("RACK_ENV") == rails_mode

if email_run
  require File.expand_path("config/boot")
  require File.expand_path("config/application")
  require_relative "database"
  RegistrationE2eDatabase.bind_development_to_test!
end
require File.expand_path("config/environment")
effective = ActiveRecord::Base.configurations.configs_for(env_name: rails_mode, include_hidden: true)
Umaxica::TestEnvironment::DatabaseSafety.verify_catalog!(configurations: effective, rails_environment: "test")
case action
when "telephone_otp"
  abort("Expected a dedicated test number") unless /\A\+8190[0-9]{8}\z/.match?(input)
  digest = IdentifierBlindIndex.bidx_for_telephone(input, realm: "app")
  challenge = ClientTelephoneCeremonyTransaction.where(
    surface: "app", operation: "sign_up", normalized_number_digest: digest,
  ).sole
  abort("Test OTP is no longer live") unless challenge.telephone_otp_deliverable?(
    generation: challenge.otp_generation, at: ClientTelephoneCeremonyTransaction.database_now,
  )

  puts "LOCAL_OTP=#{challenge.reissue_telephone_otp!}"
when "email_otp"
  abort("Expected a dedicated test email") unless /\Aregistration-[0-9]{8}@example\.com\z/.match?(input)
  digest = IdentifierBlindIndex.bidx_for_email(input, realm: "app")
  challenge = ClientEmailCeremonyTransaction.where(
    surface: "app", operation: "sign_up", normalized_email_digest: digest,
  ).sole
  abort("Test OTP is no longer live") unless challenge.email_otp_deliverable?(
    generation: challenge.otp_generation, at: ClientEmailCeremonyTransaction.database_now,
  )

  puts "LOCAL_OTP=#{challenge.reissue_email_otp!}"
when "cancel_email", "cancel_telephone"
  reference, contact = input.split(" ", 2)
  abort("Invalid cancellation reference") unless /\A[A-Za-z0-9_-]{21}\z/.match?(reference)
  method = action.delete_prefix("cancel_")
  if method == "email"
    abort("Expected a dedicated test email") unless /\Aregistration-[0-9]{8}@example\.com\z/.match?(contact)
    challenges = ClientEmailCeremonyTransaction.where(
      normalized_email_digest: IdentifierBlindIndex.bidx_for_email(contact, realm: "app"),
    )
  else
    abort("Expected a dedicated test number") unless /\A\+8190[0-9]{8}\z/.match?(contact)
    challenges = ClientTelephoneCeremonyTransaction.where(
      normalized_number_digest: IdentifierBlindIndex.bidx_for_telephone(contact, realm: "app"),
    )
  end

  transaction = ClientOidcAuthorizationTransaction.find_by!(transaction_id: reference, surface: "app")
  binding = ClientAuthAdmissionBinding.where(authorization_transaction_id: transaction.id)
    .joins(:sign_up_flows).where(client_sign_up_flows: { entry_method: method }).sole
  flow = binding.sign_up_flows.find_by!(entry_method: method)
  ceremony = ClientAuthCeremonySession.find(binding.admitted_auth_ceremony_session_id)
  otp = challenges.where(
    surface: "app", operation: "sign_up", actor_ref: reference,
    session_ref: ceremony.sid_digest,
  ).sole
  abort("Cancellation was not persisted") unless transaction.canceled? && transaction.browser_session_ref.blank? &&
    ceremony.cancelled? && flow.status_id == ClientSignUpFlowStatus::CANCELLED &&
    otp.otp_cancelled_at.present? && otp.otp_consumed_at.nil?

  puts "CANCELLATION_CONFIRMED"
when "root_passkey", "root_email"
  reference, epoch = input.split(" ", 2)
  abort("Invalid issuance observation") unless /\A[A-Za-z0-9_-]{21}\z/.match?(reference) && /\A[0-9]+\z/.match?(epoch)
  epoch = Integer(epoch, 10)
  transaction = ClientOidcAuthorizationTransaction.find_by!(transaction_id: reference, surface: "app")
  ceremony = ClientAuthCeremonySession.find_by!(
    authorization_transaction_ref: reference, status_id: AuthCeremonySession::STATUS_COMPLETED,
  )
  root = ClientToken.find_by!(
    public_id: transaction.browser_session_ref,
    subject_public_id: ceremony.authentication_subject_ref,
  )
  abort("Registration evidence did not reach the Visa root") unless transaction.base_finalized? &&
    ceremony.authentication_epoch == epoch && root.authentication_epoch == epoch &&
    root.established_authentication_method == action.delete_prefix("root_")

  puts "VISA_ROOT_CONFIRMED"
else
  abort("Unsupported registration observation")
end
