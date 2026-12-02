# frozen_string_literal: true

class BaseSignInReservationWriter
  Realm = Data.define(
    :record, :reservation, :activation, :prior_revocation, :transaction, :par_context, :binding,
    :root, :limit, :client_id, :resource_type, :grant, :credential, :delivery, :consumption,
  )
  REALMS = {
    "app" => Realm.new(
      OpBaseAppRecord, OpBaseAppSignInReservation, OpBaseAppSignInActivation, OpBaseAppSignInPriorRevocation,
      ClientOidcAuthorizationTransaction, ClientOidcParContext, ClientAuthAdmissionBinding,
      ClientToken, 2, "base-app-ww", "client",
      OpAppGrant, OpBaseAppSignInActivationCredential, OpBaseAppSignInCookieDelivery,
      OpBaseAppSignInCookieDeliveryConsumption,
    ),
    "org" => Realm.new(
      OpBaseOrgRecord, OpBaseOrgSignInReservation, OpBaseOrgSignInActivation, OpBaseOrgSignInPriorRevocation,
      OperatorOidcAuthorizationTransaction, OperatorOidcParContext, OperatorAuthAdmissionBinding,
      OperatorToken, 1, "base-org-ww", "operator",
      OpOrgGrant, OpBaseOrgSignInActivationCredential, OpBaseOrgSignInCookieDelivery,
      OpBaseOrgSignInCookieDeliveryConsumption,
    ),
  }.freeze
  TRANSITIONS = { "pending" => %w(activated cancelled expired).freeze }.freeze
  PUBLIC_ID = /\A[A-Za-z0-9_-]{21}\z/
  LOCATOR = /\A[A-Za-z0-9_-]{43}\z/
  PROOF_TYPE = "base-sign-in-activation+jwt"

  class Refused < StandardError; end

  class DispositionNotDue < StandardError; end

  def initialize(realm:)
    @realm_name = realm.to_s
    @realm = REALMS.fetch(@realm_name)
  end

  public

  def lock_subject!(subject)
    if @realm_name == "app"
      ClientOidcSessionResolution.lock_subject!(subject)
    else
      high, low = Digest::SHA256.digest("oidc-session-resolution:org:#{subject}").unpack("l>l>")
      @realm.record.connection_pool.with_connection do |connection|
        connection.execute("DO $$ BEGIN PERFORM pg_advisory_xact_lock(#{high}, #{low}); END $$")
      end
    end
  end

  def pending_count(subject:, now:)
    @realm.reservation.where(subject_ref: subject, state: "pending")
      .where(@realm.reservation.arel_table[:deadline_at].gt(now)).count
  end

  def capacity
    @realm.limit
  end

  # Called under the same subject and authorization transaction locks as the result admission.
  def reserve!(authorization:, binding:, evidence:, now:, prior_roots: [])
    deadline = [authorization.expires_at, authorization.login_challenge_expires_at, binding.curfew_at].min
    raise Refused unless deadline > now && authorization.client_id == @realm.client_id

    sender_thumbprint = @realm.par_context.find_by!(transaction_id: authorization.id).dpop_jkt
    raise Refused unless sender_thumbprint.to_s.match?(/\A[A-Za-z0-9_-]{43}\z/)
    raise Refused if @realm.reservation.exists?(authorization_transaction_id: authorization.id)
    raise Refused if active_count(
      authorization.actor_ref,
      now,
    ) + pending_count(subject: authorization.actor_ref, now:) >= capacity

    reservation = @realm.reservation.create!(
      public_id: PublicId.generate, authorization_transaction_id: authorization.id, client_id: @realm.client_id,
      subject_ref: authorization.actor_ref, browser_binding_digest: binding.base_browser_digest,
      sender_thumbprint:, authentication_evidence_id: evidence.id,
      deadline_at: deadline, state: "pending",
    )
    prior_roots.each do |root|
      @realm.prior_revocation.create!(reservation_id: reservation.id, prior_root_session_id: root.id)
    end
    reservation
  end

  def redeem!(code:, redirect_uri:, code_verifier:, sender_thumbprint:)
    reference = code.to_s[/\Ap_([A-Za-z0-9_-]{21})\z/, 1]
    with_reservation(reference, sender_thumbprint:) do |reservation, now|
      raise Refused unless reservation.state == "pending" && now < reservation.deadline_at

      authorization = authorization_for(reservation)
      challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(code_verifier.to_s), padding: false)
      raise Refused unless code_verifier.to_s.match?(/\A[A-Za-z0-9._~-]{43,128}\z/)
      raise Refused unless authorization.redirect_uri == redirect_uri &&
        ActiveSupport::SecurityUtils.secure_compare(challenge, authorization.pkce_challenge.code_challenge)

      {
        reservation: reservation.public_id,
        subject: reservation.subject_ref,
        deadline_at: reservation.deadline_at.iso8601(6),
        revision: reservation.revision,
      }
    end
  end

  def activate!(reference:, completion:, revision:, sender_thumbprint:)
    raise Refused unless PUBLIC_ID.match?(completion.to_s)

    with_reservation(reference, sender_thumbprint:) do |reservation, now|
      if reservation.state == "cancelled"
        next { reservation: reservation.public_id, completion:, outcome: "cancelled" }
      end

      if reservation.state == "activated"
        next activation_response!(reservation, completion, now)
      end

      raise Refused unless reservation.state == "pending" && activation_window_open?(reservation, now)
      raise Refused unless revision == reservation.revision

      subject = reservation.subject_ref
      raise Refused if active_count(subject, now) + pending_count(subject:, now:) > capacity

      authorization = authorization_for(reservation)
      binding = @realm.binding.lock.find_by!(
        authorization_transaction_id: authorization.id,
        admitted_auth_ceremony_session_id: reservation.authentication_evidence_id,
        base_browser_digest: reservation.browser_binding_digest,
      )
      root, browser_refresh = VisaAppOidcAuthorizationResultFinalizer.new(
        transaction: authorization, binding:,
        current_root: nil,
      )
        .activate_reserved_root!
      committed_at = @realm.reservation.database_now
      raise Refused unless activation_window_open?(reservation, committed_at)

      activation = @realm.activation.create!(
        reservation_id: reservation.id, completion_id: completion, root_session_id: root.id, activated_at: committed_at,
      )
      issue_credentials!(reservation, activation, authorization, root, browser_refresh, committed_at)
      raise Refused unless activation_window_open?(reservation, @realm.reservation.database_now)

      transition!(reservation, "activated")
      activation_response!(reservation, completion, committed_at)
    end
  end

  def activation_status!(reference:, completion:, sender_thumbprint:)
    with_reservation(reference, sender_thumbprint:) do |reservation, _now|
      find_activation!(reservation, completion)
      { reservation: reference, completion:, outcome: "activated" }
    end
  end

  def cancel!(reference:, revision:, sender_thumbprint:)
    with_reservation(reference, sender_thumbprint:) do |reservation, now|
      if reservation.state == "pending" && now < reservation.deadline_at && reservation.revision == revision
        transition!(reservation, "cancelled")
      elsif reservation.state != "cancelled"
        raise Refused
      end

      { reservation: reservation.public_id, outcome: reservation.state }
    end
  end

  def expire!(reference:)
    with_reservation(reference) do |reservation, now|
      transition!(reservation, "expired") if reservation.state == "pending" && now >= reservation.deadline_at
    end
  end

  def disposition!(reference:, completion:, base_outcome:, receipt:, sender_thumbprint:)
    raise Refused unless receipt == completion && PUBLIC_ID.match?(receipt.to_s) &&
      %w(committed expired).include?(base_outcome)

    with_reservation(reference, sender_thumbprint:) do |reservation, now|
      response = { reservation: reference, completion:, outcome: base_outcome }
      if base_outcome == "expired"
        record_base_expiry!(reservation, completion, receipt, now)
        next response
      end

      activation = find_activation!(reservation, completion)
      stop_class = OpAuthorityStopCommitter.stop_class(@realm_name)
      raise Refused if stop_class.exists?(
        authority_evidence_ref: "base-sign-in-expired:#{receipt}", principal_public_id: reservation.subject_ref,
      )

      locator = delivery_locator(reservation, activation)
      delivery =
        @realm.delivery.find_or_create_by!(activation_id: activation.id) do |delivery|
          delivery.locator_digest = Digest::SHA256.hexdigest(locator)
          delivery.deadline_at = reservation.deadline_at
        end
      next response if now >= delivery.deadline_at || @realm.consumption.exists?(delivery_id: delivery.id)

      response.merge(delivery: "/sign/in/session_delivery?reference=#{locator}")
    end
  end

  def browser_delivery!(locator:, browser_nonce:, consume:)
    raise Refused unless LOCATOR.match?(locator.to_s) && LOCATOR.match?(browser_nonce.to_s)

    found =
      @realm.record.connected_to(role: :writing) do
        delivery = @realm.delivery.find_by!(locator_digest: Digest::SHA256.hexdigest(locator))
        activation = @realm.activation.find(delivery.activation_id)
        [delivery, activation, @realm.reservation.find(activation.reservation_id).public_id]
      end
    delivery, activation, reference = found
    with_reservation(reference) do |reservation, now|
      raise Refused unless now < delivery.deadline_at && reservation.state == "activated"
      raise Refused if @realm.consumption.exists?(delivery_id: delivery.id)

      authorization = authorization_for(reservation)
      binding = verify_delivery_browser!(reservation, authorization, browser_nonce)
      root = live_root!(activation, now)
      destination = delivery_destination!(authorization)
      next destination unless consume

      cookies = complete_browser_delivery!(delivery, activation, authorization, binding, root, now)
      [cookies, destination]
    end
  rescue ActiveRecord::RecordNotFound
    raise Refused
  end

  private

  def issue_credentials!(reservation, activation, authorization, root, browser_refresh, now)
    grant, result = OidcAuthorizationCodeRedemptionService.issue_activated_base_grant!(
      transaction: authorization, root:, dpop_jkt: reservation.sender_thumbprint, decision_time: now,
    )
    @realm.credential.create!(
      activation_id: activation.id, grant_ref: grant.public_id, expires_at: reservation.deadline_at,
      encrypted_credentials: credential_cipher.encrypt_and_sign(
        result.token_response.slice(:id_token, :refresh_token).stringify_keys.merge(
          "refresh_expires_at" => result.refresh_expires_at.to_i,
          "id_expires_at" => (now + OidcIdTokenIssuer::TOKEN_TTL).to_i,
          "browser_refresh" => browser_refresh,
        ),
      ),
    )
  end

  def credential_cipher
    cipher = "aes-256-gcm"
    key = Rails.application.key_generator.generate_key(
      "visa-base-sign-in-credentials-#{@realm_name}", ActiveSupport::MessageEncryptor.key_len(cipher),
    )
    ActiveSupport::MessageEncryptor.new(key, cipher:, serializer: JSON)
  end

  def delivery_locator(reservation, activation)
    key = Rails.application.key_generator.generate_key("visa-base-sign-in-delivery-#{@realm_name}", 32)
    digest = OpenSSL::HMAC.digest("SHA256", key, "#{reservation.public_id}:#{activation.completion_id}")
    Base64.urlsafe_encode64(digest, padding: false)
  end

  def verify_delivery_browser!(reservation, authorization, browser_nonce)
    binding = @realm.binding.find_by!(
      authorization_transaction_id: authorization.id,
      admitted_auth_ceremony_session_id: reservation.authentication_evidence_id,
      base_browser_digest: reservation.browser_binding_digest,
    )
    digest = AuthAdmissionBinding.browser_digest(
      surface: @realm_name, entry_ref: binding.entry_ref,
      nonce: browser_nonce,
    )
    raise Refused unless ActiveSupport::SecurityUtils.secure_compare(reservation.browser_binding_digest, digest)

    binding
  end

  def live_root!(activation, now)
    root = @realm.root.find(activation.root_session_id)
    raise Refused unless root.active_status?(now) && root.device_session_record.usable? && root.rotated_at.nil?

    root
  end

  def complete_browser_delivery!(delivery, activation, authorization, binding, root, now)
    credentials = @realm.credential.find_by!(activation_id: activation.id)
    material = credential_cipher.decrypt_and_verify(credentials.encrypted_credentials)
    cookies = VisaAppOidcAuthorizationResultFinalizer.new(transaction: authorization, binding:, current_root: nil)
      .reserved_browser_credentials(root:, refresh: material.fetch("browser_refresh"), now:)
    consumed_at = @realm.reservation.database_now
    raise Refused unless consumed_at < delivery.deadline_at

    @realm.consumption.create!(delivery_id: delivery.id, consumed_at:)
    cookies
  end

  def delivery_destination!(authorization)
    raise Refused unless OidcClientRegistry.valid_redirect_uri?(
      @realm.client_id, authorization.redirect_uri, resource_type: @realm.resource_type,
    )

    destination = URI.parse(authorization.redirect_uri)
    destination.path = "/sign/in/arrival"
    destination.query = destination.fragment = nil
    destination.to_s
  end

  def record_base_expiry!(reservation, completion, receipt, now)
    case reservation.state
    when "activated"
      compensate_expired!(reservation, find_activation!(reservation, completion), receipt, now)
    when "pending"
      raise DispositionNotDue if now < reservation.deadline_at

      transition!(reservation, "expired")
    end
  end

  def compensate_expired!(reservation, activation, receipt, now)
    raise Refused if @realm.delivery.exists?(activation_id: activation.id)
    raise DispositionNotDue if now < reservation.deadline_at

    root = @realm.root.find(activation.root_session_id)
    evidence = "base-sign-in-expired:#{receipt}"
    stopped = OpAuthorityStopCommitter.stop_expired_base_activation(
      root:, principal_public_id: reservation.subject_ref, authority_evidence_ref: evidence,
    )
    raise Refused unless stopped.stopped?
  end

  def active_count(subject, now)
    @realm.root.active_status(now).where(subject_public_id: subject, rotated_at: nil).count
  end

  def with_reservation(reference, sender_thumbprint: nil)
    raise Refused unless PUBLIC_ID.match?(reference.to_s)

    @realm.record.connected_to(role: :writing) do
      @realm.reservation.transaction do
        reference_scope = @realm.reservation.where(public_id: reference, client_id: @realm.client_id)
        subject = reference_scope.pick(:subject_ref)
        raise Refused unless subject

        lock_subject!(subject)
        reservation = reference_scope.lock.find_by!(subject_ref: subject)
        if sender_thumbprint && !ActiveSupport::SecurityUtils.secure_compare(
          reservation.sender_thumbprint,
          sender_thumbprint,
        )
          raise Refused
        end

        yield(reservation, @realm.reservation.database_now)
      end
    end
  rescue ActiveRecord::RecordNotFound, VisaAppOidcAuthorizationResultFinalizer::Refused
    raise Refused
  end

  def authorization_for(reservation)
    @realm.transaction.includes(:par_context, :pkce_challenge).find_by!(
      id: reservation.authorization_transaction_id, client_id: @realm.client_id, actor_ref: reservation.subject_ref,
    )
  end

  def transition!(reservation, state)
    raise Refused unless TRANSITIONS.fetch(reservation.state, []).include?(state)

    reservation.update!(state:, revision: reservation.revision + 1)
  end

  def find_activation!(reservation, completion)
    raise Refused unless reservation.state == "activated"

    @realm.activation.find_by!(reservation_id: reservation.id, completion_id: completion)
  end

  # JWT NumericDates use whole seconds. Do not commit credentials when the
  # proof would already be expired at its first usable wire timestamp.
  def activation_window_open?(reservation, now)
    now.to_i < reservation.deadline_at.to_i
  end

  def activation_response!(reservation, completion, now)
    activation = find_activation!(reservation, completion)
    response = { reservation: reservation.public_id, completion:, outcome: "activated" }
    return response unless activation_window_open?(reservation, now)

    root = live_root!(activation, now)
    authorization = authorization_for(reservation)
    credential = @realm.credential.find_by!(activation_id: activation.id)
    grant = @realm.grant.currently_usable_at(now).find_by!(public_id: credential.grant_ref)
    raise Refused unless grant.active?(now)

    material = credential_cipher.decrypt_and_verify(credential.encrypted_credentials)
    lifetime = material.fetch("refresh_expires_at") - now.to_i
    raise Refused unless lifetime.positive?

    id_token = material.fetch("id_token")
    if now.to_i >= material.fetch("id_expires_at")
      id_token = OidcAuthorizationCodeRedemptionService.reissue_activated_base_id_token!(
        transaction: authorization, root:, grant:, decision_time: now,
      )
    end
    response.merge(
      evidence: activation_proof(reservation, completion, root, authorization, grant, now),
      id_token:, refresh_token: material.fetch("refresh_token"), refresh_token_expires_in: lifetime,
    )
  end

  def activation_proof(reservation, completion, root, authorization, grant, now)
    resource = @realm.resource_type
    claims = {
      typ: PROOF_TYPE,
      iss: OidcIssuer.for_resource_type(resource),
      aud: [@realm.client_id],
      sub: reservation.subject_ref,
      reservation: reservation.public_id,
      completion:,
      sid: grant.public_id,
      acr: authorization.acr,
      amr: [root.established_authentication_method],
      auth_time: authorization.authenticated_at.to_i,
      cnf: { jkt: reservation.sender_thumbprint },
      iat: now.to_i,
      exp: reservation.deadline_at.to_i,
      jti: SecureRandom.uuid,
    }
    claims[:authentication_epoch] = root.authentication_epoch if @realm_name == "app"
    issuer_id = OidcIssuer.jwt_issuer_id_for_id_token(resource_type: resource, algorithm: "PS256")
    JitSecurityJwtKeyring.encode(claims, typ: PROOF_TYPE, issuer_id:, algorithm: "PS256")
  end
end
