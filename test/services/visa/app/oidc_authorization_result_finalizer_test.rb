# frozen_string_literal: true

require "test_helper"

class VisaAppOidcAuthorizationResultFinalizerTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = []

  SUBJECT = "a" * 21
  ORG_SUBJECT = "0123456789ABCDEF"

  setup do
    @connection = new_store_connection
    @store = Valkey::AuthState::OpaqueAdmissionStore.new(connection: @connection)
    @transaction = create_authorized_result
    @binding = @result_binding
    @payload = @result_payload
  end

  teardown do
    if @connection
      Umaxica::Valkey::Cleanup.delete_by_prefix(@connection, prefix: "#{@namespace}:")
      @connection.close
    end
  end

  test "ordinary PAR authentication for App and Org reserves capacity without issuing a root or code" do
    app_authorization = create_authorized_result(intent: "authentication")
    org_authorization, org_binding, org_payload = create_authorized_org_result(intent: "authentication")
    cases = [
      [app_authorization, @result_binding, @result_payload, OpBaseAppSignInReservation, ClientToken,
       ClientOidcAuthorizationCode,],
      [org_authorization, org_binding, org_payload, OpBaseOrgSignInReservation, OperatorToken,
       OperatorOidcAuthorizationCode,],
    ]
    cases.each do |authorization, binding, payload, reservations, roots, codes|
      FeatureFlags.stub(:enabled?, ->(name) { name == :base_sign_in_completion_available }) do
        assert_no_difference [-> { roots.count }, -> { codes.count }] do
          result = VisaAppOidcAuthorizationResultFinalizer.call!(
            transaction: authorization, binding:, result_payload: payload, current_root: nil,
          )

          reservation = reservations.find_by!(authorization_transaction_id: authorization.id)

          assert_equal "p_#{reservation.public_id}", result.authorization_code
          assert_equal "pending", reservation.state
          assert_equal 0, reservation.revision
          assert_operator reservation.deadline_at, :<=, binding.curfew_at
          assert_not authorization.reload.base_finalized?
        end
      end
    end
  end

  test "a reservation ceases counting at its deadline before expiry cleanup and stays terminal on retry" do
    result =
      FeatureFlags.stub(:enabled?, ->(name) { name == :base_sign_in_completion_available }) do
        VisaAppOidcAuthorizationResultFinalizer.call!(
          transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
        )
      end
    reservation = OpBaseAppSignInReservation.find_by!(public_id: result.authorization_code.delete_prefix("p_"))
    writer = BaseSignInReservationWriter.new(realm: "app")

    assert_equal 1, writer.pending_count(subject: SUBJECT, now: reservation.deadline_at - 1.second)
    assert_equal 0, writer.pending_count(subject: SUBJECT, now: reservation.deadline_at)
    assert_equal 0, writer.pending_count(subject: SUBJECT, now: reservation.deadline_at + 1.second)
    OpBaseAppSignInReservation.stub(:database_now, reservation.deadline_at) do
      2.times { writer.expire!(reference: reservation.public_id) }
    end

    assert_equal "expired", reservation.reload.state
    assert_equal 1, reservation.revision
    assert_empty ClientToken.where(subject_public_id: SUBJECT)
  end

  test "the first activation wins and the same completion returns the committed Visa root" do
    reservation = reserve_pending_app!
    writer = BaseSignInReservationWriter.new(realm: "app")
    binding = { reference: reservation.public_id, sender_thumbprint: reservation.sender_thumbprint }
    completion = "C" * 21
    once = writer.activate!(**binding, completion:, revision: 0)
    replay = writer.activate!(**binding, completion:, revision: 0)
    activation = OpBaseAppSignInActivation.find_by!(reservation_id: reservation.id)
    root = ClientToken.find(activation.root_session_id)
    grant = OpAppGrant.find_by!(client_token_id: root.id)
    ciphertext = OpBaseAppSignInActivationCredential.find_by!(activation_id: activation.id).encrypted_credentials

    [once, replay].each do |result|
      assert_equal "activated", result.fetch(:outcome)
      encoded = result.fetch(:evidence)
      header = JitSecurityJwtKeyring.parse_header(encoded)
      public_key = JitSecurityJwtKeyring.public_key_for(
        header.fetch("kid"),
        issuer_id: OidcIssuer.jwt_issuer_id_for_id_token(resource_type: "client", algorithm: "PS256"),
      )
      claims, = JWT.decode(encoded, public_key, true, algorithm: "PS256")

      assert_equal "base-sign-in-activation+jwt", header.fetch("typ")
      id_claims, = JWT.decode(result.fetch(:id_token), nil, false)

      assert_equal grant.public_id, claims.fetch("sid")
      assert_equal grant.public_id, id_claims.fetch("sid")
      assert_equal id_claims.fetch("authentication_epoch"), claims.fetch("authentication_epoch")
      assert_operator result.fetch(:refresh_token_expires_in), :>, 0
      assert_not_includes ciphertext, result.fetch(:refresh_token)
      assert_equal completion, claims.fetch("completion")
    end
    assert_equal once.fetch(:refresh_token), replay.fetch(:refresh_token)
    assert_equal(
      { reservation: reservation.public_id, completion:, outcome: "activated" },
      writer.activation_status!(**binding, completion:),
    )
    assert_equal 1, ClientToken.where(subject_public_id: SUBJECT).count
    assert_raises(BaseSignInReservationWriter::Refused) { writer.cancel!(**binding, revision: 0) }
    assert_raises(BaseSignInReservationWriter::Refused) do
      writer.activate!(**binding, completion: "D" * 21, revision: 0)
    end
  end

  test "the activation endpoint requires the exact DPoP sender and never returns credentials on status reads" do
    key = OpenSSL::PKey::RSA.generate(3072)
    jwk = JWT::JWK.new(key.public_key).export.stringify_keys
    thumbprint = JitSecurityJwtThumbprintCalculator.calculate(jwk)
    ClientOidcParContext.find_by!(transaction_id: @transaction.id).update_columns(dpop_jkt: thumbprint)
    reservation = reserve_pending_app!
    path = "/oauth/base_sign_in/activation"
    options = { reservation: reservation.public_id, completion: PublicId.generate }
    host!(OidcIssuer.host_for_resource_type("client"))
    https!
    post(path, params: options.merge(revision: 0), as: :json)

    assert_response :unauthorized
    other_key = OpenSSL::PKey::RSA.generate(3072)
    other_jwk = JWT::JWK.new(other_key.public_key).export.stringify_keys
    headers = base_sign_in_fapi_headers(other_key, other_jwk, "POST", path)
    post(path, params: options.merge(revision: 0), headers:, as: :json)

    assert_response :conflict
    assert_equal "pending", reservation.reload.state
    headers = base_sign_in_fapi_headers(key, jwk, "POST", path)
    post(path, params: options.merge(revision: 0), headers:, as: :json)

    assert_response :ok
    assert_includes response.headers.fetch("Cache-Control"), "no-store"
    assert_predicate response.parsed_body.fetch("refresh_token"), :present?
    assert_predicate response.parsed_body.fetch("id_token"), :present?
    headers = base_sign_in_fapi_headers(key, jwk, "GET", path)
    get(path, params: options, headers:)

    assert_response :ok
    assert_equal options.stringify_keys.merge("outcome" => "activated"), response.parsed_body
    assert_includes response.headers.fetch("Cache-Control"), "no-store"
  end

  test "Base can acknowledge an expired reservation without a Visa activation" do
    reservation = reserve_pending_app!
    writer = BaseSignInReservationWriter.new(realm: "app")
    completion = PublicId.generate
    authority = { reference: reservation.public_id, sender_thumbprint: reservation.sender_thumbprint, completion: }

    assert_raises(BaseSignInReservationWriter::DispositionNotDue) do
      writer.disposition!(**authority, base_outcome: "expired", receipt: completion)
    end
    OpBaseAppSignInReservation.stub(:database_now, reservation.deadline_at) do
      2.times do
        disposition = writer.disposition!(**authority, base_outcome: "expired", receipt: completion)

        assert_equal "expired", disposition.fetch(:outcome)
      end
    end

    assert_equal "expired", reservation.reload.state
    assert_equal 1, reservation.revision
    assert_empty OpBaseAppSignInActivation.all
  end

  test "a committed Base disposition at the deadline cannot be compensated" do
    reservation = reserve_pending_app!
    writer = BaseSignInReservationWriter.new(realm: "app")
    completion = PublicId.generate
    authority = { reference: reservation.public_id, sender_thumbprint: reservation.sender_thumbprint, completion: }
    writer.activate!(**authority, revision: 0)

    assert_raises(BaseSignInReservationWriter::DispositionNotDue) do
      writer.disposition!(**authority, base_outcome: "expired", receipt: completion)
    end

    OpBaseAppSignInReservation.stub(:database_now, reservation.deadline_at) do
      result = writer.disposition!(**authority, base_outcome: "committed", receipt: completion)

      assert_equal "committed", result.fetch(:outcome)
      assert_not result.key?(:delivery)
      assert_equal 1, OpBaseAppSignInCookieDelivery.count
      assert_raises(BaseSignInReservationWriter::Refused) do
        writer.disposition!(**authority, base_outcome: "expired", receipt: completion)
      end
      2.times { BaseSignInReservationExpiryJob.perform_now }

      assert_empty OpBaseAppSignInActivationCredential.all
      assert_equal 1, OpBaseAppSignInActivation.count
      assert_equal 1, OpBaseAppSignInCookieDelivery.count
    end
  end

  test "a Base expiry receipt stops the exact activated Visa root once" do
    reservation = reserve_pending_app!
    writer = BaseSignInReservationWriter.new(realm: "app")
    completion = PublicId.generate
    authority = { reference: reservation.public_id, sender_thumbprint: reservation.sender_thumbprint, completion: }
    writer.activate!(**authority, revision: 0)
    activation = OpBaseAppSignInActivation.find_by!(reservation_id: reservation.id)
    root = ClientToken.find(activation.root_session_id)

    OpBaseAppSignInReservation.stub(:database_now, reservation.deadline_at) do
      assert_difference OpAppAuthorityStop.method(:count), 1 do
        2.times do
          disposition = writer.disposition!(**authority, base_outcome: "expired", receipt: completion)

          assert_equal "expired", disposition.fetch(:outcome)
        end
      end

      assert_predicate root.reload, :revoked?
      assert_not OpAppGrant.find_by!(client_token_id: root.id).active?
      assert_raises(BaseSignInReservationWriter::Refused) do
        writer.disposition!(**authority, base_outcome: "committed", receipt: completion)
      end
    end
  end

  test "App and Org deliver activated Visa cookies only on the bound browser POST" do
    org_authorization, org_binding, org_payload = create_authorized_org_result
    cases = [
      ["app", @transaction, @binding, @payload, OpBaseAppSignInReservation, OpBaseAppSignInCookieDeliveryConsumption,
       "PUBLIC_VISA_SERVICE_URL", :visa_app_sign_in_session_delivery_path, @app_browser_nonce,],
      ["org", org_authorization, org_binding, org_payload, OpBaseOrgSignInReservation,
       OpBaseOrgSignInCookieDeliveryConsumption, "PUBLIC_VISA_STAFF_URL", :visa_org_sign_in_session_delivery_path,
       @org_browser_nonce,],
    ]
    cases.each do |realm, authorization, admission, payload, reservations, consumptions, host_key, route, nonce|
      writer, authority, committed = arrange_delivery(realm, authorization, admission, payload, reservations)

      assert_delivery_browser!(committed, host_key, route, nonce, consumptions, authorization.redirect_uri)

      assert_equal(
        { reservation: authority.fetch(:reference), completion: authority.fetch(:completion), outcome: "committed" },
        writer.disposition!(**authority, base_outcome: "committed", receipt: authority.fetch(:completion)),
      )
    end
  end

  test "the first cancellation prevents an activation" do
    reservation = reserve_pending_app!
    writer = BaseSignInReservationWriter.new(realm: "app")
    binding = { reference: reservation.public_id, sender_thumbprint: reservation.sender_thumbprint }

    assert_equal "cancelled", writer.cancel!(**binding, revision: 0).fetch(:outcome)
    completion = "C" * 21

    assert_equal(
      { reservation: reservation.public_id, completion:, outcome: "cancelled" },
      writer.activate!(**binding, completion:, revision: 0),
    )
    assert_raises(BaseSignInReservationWriter::Refused) do
      writer.activate!(**binding.merge(sender_thumbprint: "x" * 43), completion:, revision: 0)
    end
    assert_empty ClientToken.where(subject_public_id: SUBJECT)
  end

  test "finalizes the Visa root and one database authorization code from a consumed Auth result" do
    result =
      with_access_token do
        VisaAppOidcAuthorizationResultFinalizer.call!(
          transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
        )
      end

    persisted = ClientOidcAuthorizationTransaction.includes(:authorization_code).find(@transaction.id)
    code = persisted.authorization_code
    root = result.root_token.reload

    assert_predicate persisted, :base_finalized?
    assert_predicate persisted, :consumed?
    assert_equal root.public_id, persisted.browser_session_ref
    assert_equal SUBJECT, root.subject_public_id
    assert_equal 7, root.authentication_epoch
    assert_equal "passkey", root.established_authentication_method
    assert_equal "signed-browser-access-token", result.access_token
    assert_match(/\A[A-Za-z0-9_-]{43}\z/, result.authorization_code)
    assert_equal Digest::SHA256.digest(result.authorization_code), code.code_digest
    assert_operator code.expires_at, :<=, root.discard_at
    assert_equal 1, ClientOidcAuthorizationCode.where(transaction_id: persisted.id).count
    assert_equal ClientToken.digest_refresh_token(result.refresh_token.split(".", 2).last), root.refresh_token_digest
  end

  test "an App all-sessions Governance receipt blocks initial root issuance" do
    OpAppGovernanceRevocationReceipt.create!(
      command_id: SecureRandom.uuid, issuer: "https://governance.example.test",
      command_digest: Digest::SHA256.digest("app-initial-stop"),
      command: {
        "sub" => "cli_#{SUBJECT}",
        "scope" => "all_sessions",
        "realm" => "app",
        "actor" => "cli_#{SUBJECT}",
        "reason" => "sign_risk",
      },
      committed_at: authenticated_at_for(@transaction),
    )

    error =
      assert_raises(VisaAppOidcAuthorizationResultFinalizer::Refused) do
        VisaAppOidcAuthorizationResultFinalizer.call!(
          transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
        )
      end

    assert_equal "authentication_precedes_account_stop", error.reason_code
    assert_empty ClientToken.where(subject_public_id: SUBJECT)
    assert_not ClientOidcAuthorizationCode.exists?(transaction_id: @transaction.id)
    assert_not ClientOidcSessionResolution.exists?(transaction_id: @transaction.id)
    assert_not @transaction.reload.base_finalized?
  end

  test "an App all-sessions Governance receipt before authentication permits root issuance" do
    OpAppGovernanceRevocationReceipt.create!(
      command_id: SecureRandom.uuid, issuer: "https://governance.example.test",
      command_digest: Digest::SHA256.digest("app-prior-stop"),
      command: {
        "sub" => "cli_#{SUBJECT}",
        "scope" => "all_sessions",
        "realm" => "app",
        "actor" => "cli_#{SUBJECT}",
        "reason" => "sign_risk",
      },
      committed_at: authenticated_at_for(@transaction) - 1.second,
    )

    result =
      with_access_token do
        VisaAppOidcAuthorizationResultFinalizer.call!(
          transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
        )
      end

    assert_equal SUBJECT, result.root_token.reload.subject_public_id
    assert_predicate @transaction.reload, :base_finalized?
  end

  test "an App all-sessions Governance receipt after authentication blocks initial root issuance" do
    OpAppGovernanceRevocationReceipt.create!(
      command_id: SecureRandom.uuid, issuer: "https://governance.example.test",
      command_digest: Digest::SHA256.digest("app-newer-stop"),
      command: {
        "sub" => "cli_#{SUBJECT}",
        "scope" => "all_sessions",
        "realm" => "app",
        "actor" => "cli_#{SUBJECT}",
        "reason" => "sign_risk",
      },
      committed_at: authenticated_at_for(@transaction) + 1.second,
    )

    error =
      assert_raises(VisaAppOidcAuthorizationResultFinalizer::Refused) do
        VisaAppOidcAuthorizationResultFinalizer.call!(
          transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
        )
      end

    assert_equal "authentication_precedes_account_stop", error.reason_code
    assert_empty ClientToken.where(subject_public_id: SUBJECT)
    assert_not @transaction.reload.base_finalized?
  end

  test "an App principal cutoff blocks older evidence before session resolution admission" do
    roots = Array.new(3) { ClientToken.create!(subject_public_id: SUBJECT, authentication_epoch: 0) }
    OpAuthorityStopCommitter.stop_principal(
      realm: "app", roots: [], cause: "identity_stop", principal_public_id: SUBJECT,
      authority_evidence_ref: "app-initial-cutoff", cutoff_epoch: 8,
    )

    error =
      assert_raises(VisaAppOidcAuthorizationResultFinalizer::Refused) do
        VisaAppOidcAuthorizationResultFinalizer.call!(
          transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
        )
      end

    assert_equal "authentication_precedes_account_stop", error.reason_code
    assert roots.all?(&:active?)
    assert_not ClientOidcAuthorizationCode.exists?(transaction_id: @transaction.id)
    assert_not ClientOidcSessionResolution.exists?(transaction_id: @transaction.id)
    assert_not @transaction.reload.base_finalized?
  end

  test "an App authentication at the recorded cutoff epoch remains eligible" do
    OpAuthorityStopCommitter.stop_principal(
      realm: "app", roots: [], cause: "identity_stop", principal_public_id: SUBJECT,
      authority_evidence_ref: "app-equal-cutoff", cutoff_epoch: 7,
    )

    result =
      with_access_token do
        VisaAppOidcAuthorizationResultFinalizer.call!(
          transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
        )
      end

    assert_equal 7, result.root_token.reload.authentication_epoch
    assert_predicate @transaction.reload, :base_finalized?
  end

  test "an App authentication newer than the recorded cutoff epoch remains eligible" do
    OpAuthorityStopCommitter.stop_principal(
      realm: "app", roots: [], cause: "identity_stop", principal_public_id: SUBJECT,
      authority_evidence_ref: "app-older-cutoff", cutoff_epoch: 6,
    )

    result =
      with_access_token do
        VisaAppOidcAuthorizationResultFinalizer.call!(
          transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
        )
      end

    assert_equal 7, result.root_token.reload.authentication_epoch
    assert_predicate @transaction.reload, :base_finalized?
  end

  test "an Org all-sessions Governance receipt blocks initial root issuance" do
    transaction, binding, payload = create_authorized_org_result
    OpOrgGovernanceRevocationReceipt.create!(
      command_id: SecureRandom.uuid, issuer: "https://governance.example.test",
      command_digest: Digest::SHA256.digest("org-initial-stop"),
      command: {
        "sub" => "opr_#{ORG_SUBJECT}",
        "scope" => "all_sessions",
        "realm" => "org",
        "actor" => "opr_#{ORG_SUBJECT}",
        "reason" => "sign_risk",
      },
      committed_at: authenticated_at_for(transaction),
    )

    error =
      assert_raises(VisaAppOidcAuthorizationResultFinalizer::Refused) do
        VisaAppOidcAuthorizationResultFinalizer.call!(
          transaction:, binding:, result_payload: payload, current_root: nil,
        )
      end

    assert_equal "authentication_precedes_account_stop", error.reason_code
    assert_empty OperatorToken.where(subject_public_id: ORG_SUBJECT)
    assert_not OperatorOidcAuthorizationCode.exists?(transaction_id: transaction.id)
    assert_not transaction.reload.base_finalized?
  end

  test "an Org authorization with empty PAR optionals reaches code issuance" do
    transaction, binding, payload = create_authorized_org_result(state: "", nonce: "", dpop_jkt: "")
    result =
      with_access_token do
        VisaAppOidcAuthorizationResultFinalizer.call!(
          transaction:, binding:, result_payload: payload, current_root: nil,
        )
      end

    assert_predicate result.authorization_code, :present?
    assert_equal "", transaction.reload.state
    assert_equal "", transaction.reload.nonce
    assert_predicate transaction.reload, :base_finalized?
  end

  test "an Org all-sessions Governance receipt before authentication permits root issuance" do
    transaction, binding, payload = create_authorized_org_result
    OpOrgGovernanceRevocationReceipt.create!(
      command_id: SecureRandom.uuid, issuer: "https://governance.example.test",
      command_digest: Digest::SHA256.digest("org-prior-stop"),
      command: {
        "sub" => "opr_#{ORG_SUBJECT}",
        "scope" => "all_sessions",
        "realm" => "org",
        "actor" => "opr_#{ORG_SUBJECT}",
        "reason" => "sign_risk",
      },
      committed_at: authenticated_at_for(transaction) - 1.second,
    )

    result =
      with_access_token do
        VisaAppOidcAuthorizationResultFinalizer.call!(
          transaction:, binding:, result_payload: payload, current_root: nil,
        )
      end

    assert_equal ORG_SUBJECT, result.root_token.reload.subject_public_id
    assert_predicate transaction.reload, :base_finalized?
  end

  test "an Org all-sessions Governance receipt after authentication blocks initial root issuance" do
    transaction, binding, payload = create_authorized_org_result
    OpOrgGovernanceRevocationReceipt.create!(
      command_id: SecureRandom.uuid, issuer: "https://governance.example.test",
      command_digest: Digest::SHA256.digest("org-newer-stop"),
      command: {
        "sub" => "opr_#{ORG_SUBJECT}",
        "scope" => "all_sessions",
        "realm" => "org",
        "actor" => "opr_#{ORG_SUBJECT}",
        "reason" => "sign_risk",
      },
      committed_at: authenticated_at_for(transaction) + 1.second,
    )

    error =
      assert_raises(VisaAppOidcAuthorizationResultFinalizer::Refused) do
        VisaAppOidcAuthorizationResultFinalizer.call!(
          transaction:, binding:, result_payload: payload, current_root: nil,
        )
      end

    assert_equal "authentication_precedes_account_stop", error.reason_code
    assert_empty OperatorToken.where(subject_public_id: ORG_SUBJECT)
    assert_not transaction.reload.base_finalized?
  end

  test "an Org principal cutoff blocks older evidence before root issuance" do
    transaction, binding, payload = create_authorized_org_result
    OpAuthorityStopCommitter.stop_principal(
      realm: "org", roots: [], cause: "identity_stop", principal_public_id: ORG_SUBJECT,
      authority_evidence_ref: "org-initial-cutoff", cutoff_epoch: 8,
    )

    error =
      assert_raises(VisaAppOidcAuthorizationResultFinalizer::Refused) do
        VisaAppOidcAuthorizationResultFinalizer.call!(
          transaction:, binding:, result_payload: payload, current_root: nil,
        )
      end

    assert_equal "authentication_precedes_account_stop", error.reason_code
    assert_empty OperatorToken.where(subject_public_id: ORG_SUBJECT)
    assert_not OperatorOidcAuthorizationCode.exists?(transaction_id: transaction.id)
    assert_not transaction.reload.base_finalized?
  end

  test "an Org authentication at the recorded cutoff epoch remains eligible" do
    transaction, binding, payload = create_authorized_org_result
    OpAuthorityStopCommitter.stop_principal(
      realm: "org", roots: [], cause: "identity_stop", principal_public_id: ORG_SUBJECT,
      authority_evidence_ref: "org-equal-cutoff", cutoff_epoch: 7,
    )

    result =
      with_access_token do
        VisaAppOidcAuthorizationResultFinalizer.call!(
          transaction:, binding:, result_payload: payload, current_root: nil,
        )
      end

    assert_equal 7, result.root_token.reload.authentication_epoch
    assert_predicate transaction.reload, :base_finalized?
  end

  test "an Org authentication newer than the recorded cutoff epoch remains eligible" do
    transaction, binding, payload = create_authorized_org_result
    OpAuthorityStopCommitter.stop_principal(
      realm: "org", roots: [], cause: "identity_stop", principal_public_id: ORG_SUBJECT,
      authority_evidence_ref: "org-older-cutoff", cutoff_epoch: 6,
    )

    result =
      with_access_token do
        VisaAppOidcAuthorizationResultFinalizer.call!(
          transaction:, binding:, result_payload: payload, current_root: nil,
        )
      end

    assert_equal 7, result.root_token.reload.authentication_epoch
    assert_predicate transaction.reload, :base_finalized?
  end

  test "rolls back the root and code when Visa root token signing fails" do
    roots_before = ClientToken.where(subject_public_id: SUBJECT).count

    error =
      assert_raises(VisaAppOidcAuthorizationResultFinalizer::Refused) do
        SecurityJwtAuthAccessTokenCodec.stub(:encode, nil) do
          VisaAppOidcAuthorizationResultFinalizer.call!(
            transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
          )
        end
      end

    assert_equal "Visa browser authority token could not be issued", error.message
    assert_equal roots_before, ClientToken.where(subject_public_id: SUBJECT).count
    assert_nil ClientOidcAuthorizationTransaction.includes(:authorization_code).find(@transaction.id).authorization_code
    assert_not @transaction.reload.base_finalized?
    assert_predicate @transaction.reload, :authenticated?
    assert_raises(BaseAuthAdmissionCoordinator::Denied) do
      BaseAuthAdmissionCoordinator.consume_result_reference!(
        reference: @result_issuance.reference,
        surface: "app",
        transaction_ref: @transaction.transaction_id,
        expected_intent: @transaction.intent,
        store: @store,
      )
    end
  end

  test "refuses a repeated finalization after the first code was issued" do
    with_access_token do
      VisaAppOidcAuthorizationResultFinalizer.call!(
        transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
      )
    end
    code_digest = ClientOidcAuthorizationTransaction.includes(:authorization_code)
      .find(@transaction.id).authorization_code.code_digest

    assert_raises(VisaAppOidcAuthorizationResultFinalizer::Refused) do
      with_access_token do
        VisaAppOidcAuthorizationResultFinalizer.call!(
          transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
        )
      end
    end

    persisted = ClientOidcAuthorizationTransaction.includes(:authorization_code).find(@transaction.id)

    assert_predicate persisted, :base_finalized?
    assert_equal code_digest, persisted.authorization_code.code_digest
    assert_equal 1, ClientOidcAuthorizationCode.where(transaction_id: @transaction.id).count
  end

  test "refuses a consumed result after its deadline without issuing a root or code" do
    @transaction.update_column(:result_expires_at, ClientOidcAuthorizationTransaction.database_now)

    assert_no_difference -> { ClientToken.where(subject_public_id: SUBJECT).count } do
      assert_no_difference -> { ClientOidcAuthorizationCode.where(transaction_id: @transaction.id).count } do
        assert_raises(VisaAppOidcAuthorizationResultFinalizer::Refused) do
          VisaAppOidcAuthorizationResultFinalizer.call!(
            transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
          )
        end
      end
    end
    assert_not @transaction.reload.base_finalized?
  end

  test "Org permits two ordinary sessions and refuses the third" do
    subject = SecureRandom.hex(8).upcase
    roots = -> { OperatorToken.active_status.where(subject_public_id: subject, rotated_at: nil).count }

    assert_equal 0, roots.call
    2.times do |index|
      transaction, binding, payload = create_authorized_org_result(subject:)
      result =
        FeatureFlags.stub(:enabled?, false) do
          with_access_token do
            VisaAppOidcAuthorizationResultFinalizer.call!(
              transaction:, binding:, result_payload: payload,
              current_root: nil,
            )
          end
        end

      assert_instance_of VisaAppOidcAuthorizationResultFinalizer::Result, result
      assert_equal index + 1, roots.call
    end

    transaction, binding, payload = create_authorized_org_result(subject:)
    error =
      assert_raises(VisaAppOidcAuthorizationResultFinalizer::Refused) do
        FeatureFlags.stub(:enabled?, false) do
          with_access_token do
            VisaAppOidcAuthorizationResultFinalizer.call!(
              transaction:, binding:, result_payload: payload,
              current_root: nil,
            )
          end
        end
      end

    assert_equal "session_capacity_full", error.reason_code
    assert_equal OperatorToken::MAX_SESSIONS_PER_STAFF, roots.call
    assert_not transaction.reload.base_finalized?
    assert_not OperatorOidcAuthorizationCode.exists?(transaction_id: transaction.id)
  end

  test "uses the current curfew even if the result caller still holds an earlier binding snapshot" do
    ClientAuthAdmissionBinding.find(@binding.id).update_column(:curfew_at, ClientAuthAdmissionBinding.database_now)

    error =
      assert_raises(VisaAppOidcAuthorizationResultFinalizer::Refused) do
        VisaAppOidcAuthorizationResultFinalizer.call!(
          transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
        )
      end

    assert_equal "sign-in path curfew has passed", error.message
    assert_not @transaction.reload.base_finalized?
    assert_not ClientOidcAuthorizationCode.exists?(transaction_id: @transaction.id)
  end

  test "logs a finalizer refusal once using only the reason realm and reference digest" do
    finalizer = VisaAppOidcAuthorizationResultFinalizer
    events = []
    Rails.logger.stub(:warn, ->(message) { events << message }) do
      error =
        assert_raises(finalizer::Refused) do
          finalizer.call!(
            transaction: @transaction, binding: OperatorAuthAdmissionBinding.new,
            result_payload: @payload, current_root: nil,
          )
        end
      assert_equal "binding_realm_mismatch", error.reason_code
    end

    assert_equal 1, events.size
    assert_equal(
      {
        "event" => "visa.oidc.result.refused",
        "data" => {
          "realm" => "app",
          "reason_code" => "binding_realm_mismatch",
          "transaction_ref_digest" => Digest::SHA256.hexdigest(@transaction.transaction_id),
        },
      },
      JSON.parse(events.fetch(0)),
    )
  end

  test "reports a replaced session selection with a distinct refusal code" do
    finalizer = VisaAppOidcAuthorizationResultFinalizer
    Array.new(3) { ClientToken.create!(subject_public_id: SUBJECT, authentication_epoch: 0) }
    finalizer.call!(transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil)
    replacement = create_authorized_result
    finalizer.call!(
      transaction: replacement, binding: @result_binding, result_payload: @result_payload, current_root: nil,
    )

    events = []
    Rails.logger.stub(:warn, ->(message) { events << message }) do
      error =
        assert_raises(finalizer::Superseded) do
          finalizer.preview!(transaction: @transaction, binding: @binding, current_root: nil)
        end
      assert_equal "resolution_superseded", error.reason_code
    end
    assert_equal 1, events.size
    assert_equal "resolution_superseded", JSON.parse(events.fetch(0)).fetch("data").fetch("reason_code")
  end

  test "does not replace an active Visa root belonging to another actor" do
    other_root, = create_existing_root("b" * 21)
    roots_before = ClientToken.where(subject_public_id: SUBJECT).count

    assert_raises(VisaAppOidcAuthorizationResultFinalizer::Refused) do
      VisaAppOidcAuthorizationResultFinalizer.call!(
        transaction: @transaction, binding: @binding, result_payload: @payload, current_root: other_root,
      )
    end

    assert_equal roots_before, ClientToken.where(subject_public_id: SUBJECT).count
    assert_predicate other_root.reload, :active?
    assert_not @transaction.reload.base_finalized?
    assert_nil ClientOidcAuthorizationTransaction.includes(:authorization_code).find(@transaction.id).authorization_code
  end

  test "refuses to rotate a root revoked after the authorization began" do
    root, = create_existing_root(SUBJECT)
    root.revoke!

    assert_raises(VisaAppOidcAuthorizationResultFinalizer::Refused) do
      VisaAppOidcAuthorizationResultFinalizer.call!(
        transaction: @transaction, binding: @binding, result_payload: @payload, current_root: root,
      )
    end

    assert_predicate root.reload, :revoked?
    assert_not @transaction.reload.base_finalized?
    assert_nil ClientOidcAuthorizationTransaction.includes(:authorization_code).find(@transaction.id).authorization_code
  end

  %w(passkey google apple email secret).each do |method|
    test "Base #{method} code exchange requires a DPoP nonce and preserves authentication evidence" do
      if method != "passkey"
        @transaction = create_authorized_result(method:)
        @binding = @result_binding
        @payload = @result_payload
      end

      assert_equal((method == "passkey") ? "aal2" : "aal1", @transaction.reload.acr)

      private_key = OpenSSL::PKey::RSA.generate(3_072)
      jwk = JWT::JWK.new(private_key.public_key).export.stringify_keys
      jkt = JitSecurityJwtThumbprintCalculator.calculate(jwk)
      verifier = Base64.urlsafe_encode64(SecureRandom.random_bytes(32), padding: false)
      code_challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
      ClientOidcAuthorizationPkceChallenge.find_by!(
        oidc_authorization_transaction_id: @transaction.id,
      ).update!(code_challenge: code_challenge)
      ClientOidcParContext.find_by!(transaction_id: @transaction.id).update!(dpop_jkt: jkt)
      finalized =
        with_access_token do
          VisaAppOidcAuthorizationResultFinalizer.call!(
            transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
          )
        end
      client = OidcClientRegistry.find!("base-app-ww")
      endpoint = OidcIssuer.token_endpoint("client")
      code = finalized.authorization_code
      root = finalized.root_token
      dpop_proof = JWT.encode(
        {
          "htm" => "POST", "htu" => endpoint, "iat" => Time.current.to_i, "jti" => SecureRandom.uuid,
        },
        private_key,
        "PS256",
        { "typ" => "dpop+jwt", "jwk" => jwk },
      )
      nonce_challenge = OidcAuthorizationCodeRedemptionService.call(
        code:, redirect_uri: @transaction.redirect_uri, client_id: "base-app-ww", code_verifier: verifier,
        client:, dpop_proof:, token_endpoint_uri: endpoint, request_method: "POST", expected_resource_type: "client",
      )

      assert_equal "use_dpop_nonce", nonce_challenge.error
      assert_predicate nonce_challenge.dpop_nonce, :present?

      dpop_proof = JWT.encode(
        {
          "htm" => "POST",
          "htu" => endpoint,
          "iat" => Time.current.to_i,
          "jti" => SecureRandom.uuid,
          "nonce" => nonce_challenge.dpop_nonce,
        },
        private_key,
        "PS256",
        { "typ" => "dpop+jwt", "jwk" => jwk },
      )
      result = OidcAuthorizationCodeRedemptionService.call(
        code:, redirect_uri: @transaction.redirect_uri, client_id: "base-app-ww", code_verifier: verifier,
        client:, dpop_proof:, token_endpoint_uri: endpoint, request_method: "POST", expected_resource_type: "client",
      )

      assert_predicate result, :success?, result.error_description
      assert_equal "DPoP", result.token_response.fetch(:token_type)
      assert_equal "openid", result.token_response.fetch(:scope)
      assert_operator result.token_response.fetch(:expires_in), :>, 0
      assert_operator result.token_response.fetch(:expires_in), :<=, 300

      transaction = @transaction.reload
      grant = OpAppGrant.find_by!(oidc_client_id: "base-app-ww", client_token_id: root.id)
      id_claims = SecurityJwtOidcIdTokenCodec.decode(
        id_token: result.token_response.fetch(:id_token), client_id: "base-app-ww", resource_type: "client",
        jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type("client"),
        issuer: OidcIssuer.for_resource_type("client"),
      )
      access_claims = AuthenticationTokenService.decode(
        result.token_response.fetch(:access_token),
        host: OidcIssuer.host_for_resource_type("client"),
        resource_type: "client",
        issuer: OidcIssuer.for_resource_type("client"),
        audiences: [client.aud],
        jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type("client"),
      )

      assert_predicate transaction.authorization_grant_redeemed_at, :present?
      assert_predicate grant, :active?
      assert_predicate grant.refresh_token_digest, :present?
      assert_equal grant.refresh_token_expires_at, result.refresh_expires_at
      assert_operator result.refresh_expires_at, :<=, root.absolute_session_expiry
      assert_equal grant.public_id, id_claims.fetch("sid")
      assert_equal OidcIssuer.for_resource_type("client"), id_claims.fetch("iss")
      assert_equal ["base-app-ww"], id_claims.fetch("aud")
      assert_equal root.authentication_epoch, id_claims.fetch("authentication_epoch")
      assert_equal SUBJECT, id_claims.fetch("sub")
      assert_equal transaction.nonce, id_claims.fetch("nonce")
      assert_equal transaction.acr, id_claims.fetch("acr")
      assert_equal [method], id_claims.fetch("amr")
      assert_equal transaction.authenticated_at.to_i, id_claims.fetch("auth_time")
      assert_equal SUBJECT, access_claims.fetch("sub")
      assert_equal jkt, access_claims.dig("cnf", "jkt")
      assert_equal [client.aud], Array(access_claims.fetch("aud"))

      replay_nonce = DpopNonceService.generate(
        resource_type: "client", jkt: jkt, htm: "POST", htu: endpoint,
      )
      replay_proof = JWT.encode(
        {
          "htm" => "POST",
          "htu" => endpoint,
          "iat" => Time.current.to_i,
          "jti" => SecureRandom.uuid,
          "nonce" => replay_nonce,
        },
        private_key,
        "PS256",
        { "typ" => "dpop+jwt", "jwk" => jwk },
      )
      replay =
        OidcClientStoresStaticClientStore.stub(:backchannel_logout_uri_if_registered, nil) do
          OidcAuthorizationCodeRedemptionService.call(
            code:, redirect_uri: @transaction.redirect_uri, client_id: "base-app-ww", code_verifier: verifier,
            client:, dpop_proof: replay_proof, token_endpoint_uri: endpoint, request_method: "POST",
            expected_resource_type: "client",
          )
        end

      assert_equal "invalid_grant", replay.error
      grant.reload

      assert_predicate grant, :revoked?
      assert_not OpAppAuthorityStopParticipant.exists?(grant_id: grant.id)

      access_token = result.token_response.fetch(:access_token)
      userinfo_uri = OidcIssuer.userinfo_endpoint("client")
      userinfo_proof = JWT.encode(
        {
          "htm" => "GET",
          "htu" => userinfo_uri,
          "iat" => Time.current.to_i,
          "jti" => SecureRandom.uuid,
          "ath" => JitSecurityJwtThumbprintCalculator.ath(access_token),
        },
        private_key, "PS256", { "typ" => "dpop+jwt", "jwk" => jwk },
      )
      host! ENV.fetch("PUBLIC_VISA_SERVICE_URL")
      https!
      get "/oauth/userinfo", headers: { "Authorization" => "DPoP #{access_token}", "DPoP" => userinfo_proof }

      assert_response :unauthorized
    end
  end

  test "a registered App client redeems openid and profile with valid DPoP" do
    client = OidcClientRegistry.find!("core-app-jp")
    endpoint = OidcIssuer.token_endpoint("client")
    private_key = OpenSSL::PKey::RSA.generate(2048)
    jwk = JWT::JWK.new(private_key.public_key).export.stringify_keys
    jkt = JitSecurityJwtThumbprintCalculator.calculate(jwk)
    verifier = Base64.urlsafe_encode64(SecureRandom.random_bytes(32), padding: false)
    challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
    code = SecureRandom.urlsafe_base64(32)
    redirect_uri = client.redirect_uris_by_realm.fetch("client").first
    transaction = OidcAuthorizationTransactionCoordinator.issue!(
      surface: "app", intent: "sign_in", params: {
        client_id: client.client_id,
        redirect_uri:,
        response_type: "code",
        scope: "profile openid",
        state: SecureRandom.urlsafe_base64(32),
        nonce: SecureRandom.urlsafe_base64(32),
        code_challenge: challenge,
        code_challenge_method: "S256",
      },
    ).transaction
    ClientOidcParContext.create!(
      transaction_id: transaction.id, issuer: OidcIssuer.for_resource_type("client"), realm: "app",
      dpop_jkt: jkt, prompt: "omitted", max_age: -1, browser_digest: SecureRandom.random_bytes(32),
    )
    now = ClientToken.database_now
    root = ClientToken.create!(
      subject_public_id: SUBJECT, authentication_epoch: 0, authentication_event_at: now,
      established_authentication_method: "passkey", root_login_established_at: now,
    )
    transaction.register_authentication!(
      actor_ref: SUBJECT, session_ref: root.public_id, auth_method: "webauthn", acr: "aal2",
      authentication_event_at: root.authentication_event_at,
    )
    transaction.finalize_base! do |locked, decision_time|
      ClientOidcAuthorizationCode.create!(
        transaction_id: locked.id, code_digest: Digest::SHA256.digest(code),
        issued_at: decision_time, expires_at: decision_time + 30.seconds,
      )
      { status: :success, browser_session_ref: root.public_id }
    end
    fields = {
      code:,
      redirect_uri:,
      client_id: client.client_id,
      code_verifier: verifier,
      client:,
      token_endpoint_uri: endpoint,
      request_method: "POST",
      expected_resource_type: "client",
    }

    assert_equal "invalid_dpop_proof",
                 OidcAuthorizationCodeRedemptionService.call(**fields, dpop_proof: nil).error
    assert_equal "invalid_dpop_proof",
                 OidcAuthorizationCodeRedemptionService.call(**fields, dpop_proof: "malformed-proof").error

    other_key = OpenSSL::PKey::RSA.generate(2048)
    other_jwk = JWT::JWK.new(other_key.public_key).export.stringify_keys
    mismatched_proof = JWT.encode(
      { "htm" => "POST", "htu" => endpoint, "iat" => Time.current.to_i, "jti" => SecureRandom.uuid },
      other_key, "PS256", { "typ" => "dpop+jwt", "jwk" => other_jwk },
    )

    assert_equal "invalid_dpop_proof",
                 OidcAuthorizationCodeRedemptionService.call(**fields, dpop_proof: mismatched_proof).error

    nonce_challenge = OidcAuthorizationCodeRedemptionService.call(
      **fields,
      dpop_proof: JWT.encode(
        { "htm" => "POST", "htu" => endpoint, "iat" => Time.current.to_i, "jti" => SecureRandom.uuid },
        private_key, "PS256", { "typ" => "dpop+jwt", "jwk" => jwk },
      ),
    )

    assert_equal "use_dpop_nonce", nonce_challenge.error
    assert_predicate nonce_challenge.dpop_nonce, :present?
    result = OidcAuthorizationCodeRedemptionService.call(
      **fields,
      dpop_proof: JWT.encode(
        { "htm" => "POST",
          "htu" => endpoint,
          "iat" => Time.current.to_i,
          "jti" => SecureRandom.uuid,
          "nonce" => nonce_challenge.dpop_nonce, },
        private_key, "PS256", { "typ" => "dpop+jwt", "jwk" => jwk },
      ),
    )

    assert_predicate result, :success?, result.error_description
    assert_equal "profile openid", result.token_response.fetch(:scope)
    grant = OpAppGrant.find_by!(client_token_id: root.id, oidc_client_id: client.client_id)
    access_claims, = JWT.decode(result.token_response.fetch(:access_token), nil, false)

    assert_equal jkt, access_claims.fetch("cnf").fetch("jkt")
    assert_equal %w(profile openid), access_claims.fetch("scope").split
    assert_predicate transaction.reload.authorization_grant_redeemed_at, :present?
    assert_predicate grant, :active?
  end

  test "an App code without a PAR DPoP key binds the token to the proof used at redemption" do
    client = OidcClientRegistry.find!("base-app-ww")
    endpoint = OidcIssuer.token_endpoint("client")
    key = OpenSSL::PKey::RSA.generate(3_072)
    jwk = JWT::JWK.new(key.public_key).export.stringify_keys
    thumbprint = JitSecurityJwtThumbprintCalculator.calculate(jwk)
    verifier = SecureRandom.urlsafe_base64(32)
    challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
    ClientOidcAuthorizationPkceChallenge.find_by!(
      oidc_authorization_transaction_id: @transaction.id,
    ).update!(code_challenge: challenge)
    @transaction.update!(state: "", nonce: "")
    ClientOidcParContext.find_by!(transaction_id: @transaction.id).update!(dpop_jkt: "")

    finalized =
      with_access_token do
        VisaAppOidcAuthorizationResultFinalizer.call!(
          transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
        )
      end
    fields = {
      code: finalized.authorization_code,
      redirect_uri: @transaction.redirect_uri,
      client_id: client.client_id,
      code_verifier: verifier,
      client:,
      token_endpoint_uri: endpoint,
      request_method: "POST",
      expected_resource_type: "client",
    }
    proof =
      lambda do |nonce = nil|
        claims = { "htm" => "POST", "htu" => endpoint, "iat" => Time.current.to_i, "jti" => SecureRandom.uuid }
        claims["nonce"] = nonce if nonce
        JWT.encode(claims, key, "PS256", { "typ" => "dpop+jwt", "jwk" => jwk })
      end

    nonce_challenge = OidcAuthorizationCodeRedemptionService.call(**fields, dpop_proof: proof.call)

    assert_equal "use_dpop_nonce", nonce_challenge.error

    result = OidcAuthorizationCodeRedemptionService.call(
      **fields, dpop_proof: proof.call(nonce_challenge.dpop_nonce),
    )

    assert_predicate result, :success?, result.error_description
    id_claims = SecurityJwtOidcIdTokenCodec.decode(
      id_token: result.token_response.fetch(:id_token), client_id: client.client_id,
      resource_type: "client", jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type("client"),
      issuer: OidcIssuer.for_resource_type("client"),
    )
    access_claims, = JWT.decode(result.token_response.fetch(:access_token), nil, false)
    grant = OpAppGrant.find_by!(client_token_id: finalized.root_token.id, oidc_client_id: client.client_id)

    assert_not id_claims.key?("nonce")
    assert_equal thumbprint, access_claims.dig("cnf", "jkt")
    assert_equal thumbprint, grant.dpop_jkt
    assert_equal "", grant.oidc_nonce
  end

  test "App resolution code exchanges at the token endpoint with client authentication and DPoP" do
    host! ENV.fetch("PUBLIC_VISA_SERVICE_URL")
    https!
    private_key = OpenSSL::PKey::RSA.generate(3_072)
    jwk = JWT::JWK.new(private_key.public_key).export.stringify_keys
    jkt = JitSecurityJwtThumbprintCalculator.calculate(jwk)
    verifier = Base64.urlsafe_encode64(SecureRandom.random_bytes(32), padding: false)
    code_challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
    ClientOidcAuthorizationPkceChallenge.find_by!(
      oidc_authorization_transaction_id: @transaction.id,
    ).update!(code_challenge: code_challenge)
    ClientOidcParContext.find_by!(transaction_id: @transaction.id).update!(dpop_jkt: jkt)
    roots = Array.new(3) { ClientToken.create!(subject_public_id: SUBJECT, authentication_epoch: 0) }
    pending = VisaAppOidcAuthorizationResultFinalizer.call!(
      transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
    )

    assert_equal 1, pending.selections_required
    BaseAuthAdmissionCoordinator.stub(:validate_result_browser_binding!, @binding) do
      selection = Digest::SHA256.hexdigest("#{@transaction.transaction_id}:#{roots.first.public_id}")
      with_access_token do
        post visa_app_sign_in_resolution_path, params: {
          transaction_ref: @transaction.transaction_id, sessions: [selection],
        }
      end
    end

    assert_response :see_other
    callback = URI.parse(response.location)
    code = URI.decode_www_form(callback.query).to_h.fetch("code")

    assert_predicate roots.first.reload, :revoked?
    roots.drop(1).each { |root| assert_predicate root.reload, :active? }

    endpoint = OidcIssuer.token_endpoint("client")
    fields = {
      grant_type: "authorization_code",
      code:,
      redirect_uri: @transaction.redirect_uri,
      client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE,
      code_verifier: verifier,
    }
    proof = JWT.encode(
      {
        "htm" => "POST",
        "htu" => endpoint,
        "iat" => Time.current.to_i,
        "jti" => SecureRandom.uuid,
      },
      private_key,
      "PS256",
      { "typ" => "dpop+jwt", "jwk" => jwk },
    )

    mismatched_assertion = OidcClientAssertionJwt.issue(client_id: "base-app-ww", token_url: endpoint)
    mismatched_claims, = JWT.decode(mismatched_assertion, nil, false)
    post "/oauth/token", params: fields.merge(
      client_id: "core-app-jp", client_assertion: mismatched_assertion,
    ), headers: { "DPoP" => proof }

    assert_response :bad_request
    assert_equal "invalid_client", response.parsed_body.fetch("error")
    assert_not SecurityConsumedJti.exists?(
      purpose: SecurityConsumedJti::PURPOSES.fetch(:oidc_client_assertion),
      issuer: "base-app-ww",
      jti_digest: SecurityConsumedJti.digest_jti(mismatched_claims.fetch("jti")),
    )

    post "/oauth/token", params: fields.merge(
      client_assertion: mismatched_assertion,
    ), headers: { "DPoP" => proof }

    assert_response :bad_request
    assert_equal "use_dpop_nonce", response.parsed_body.fetch("error")
    assert_predicate response.headers["DPoP-Nonce"], :present?
    assert_includes response.headers.fetch("Cache-Control").split(/,\s*/), "no-store"
    assert_equal "no-cache", response.headers["Pragma"]
    nonce = response.headers.fetch("DPoP-Nonce")
    proof = JWT.encode(
      {
        "htm" => "POST",
        "htu" => endpoint,
        "iat" => Time.current.to_i,
        "jti" => SecureRandom.uuid,
        "nonce" => nonce,
      },
      private_key,
      "PS256",
      { "typ" => "dpop+jwt", "jwk" => jwk },
    )

    post "/oauth/token", params: fields.merge(
      client_assertion: OidcClientAssertionJwt.issue(client_id: "base-app-ww", token_url: endpoint),
    ), headers: { "DPoP" => proof }

    assert_response :ok
    assert_equal "DPoP", response.parsed_body.fetch("token_type")
    assert_predicate response.parsed_body.fetch("access_token"), :present?
    assert_predicate response.parsed_body.fetch("id_token"), :present?
    refresh = response.parsed_body.fetch("refresh_token")

    assert_predicate refresh, :present?
    assert_operator response.parsed_body.fetch("refresh_token_expires_in"), :>, 0
    assert_includes response.headers.fetch("Cache-Control").split(/,\s*/), "no-store"
    assert_equal "no-cache", response.headers["Pragma"]
    assert_predicate @transaction.reload.authorization_grant_redeemed_at, :present?

    refresh_fields = {
      grant_type: "refresh_token",
      refresh_token: refresh,
      client_id: "base-app-ww",
      client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE,
    }
    rotated_private_key = OpenSSL::PKey::RSA.generate(2048)
    rotated_jwk = JWT::JWK.new(rotated_private_key.public_key).export.stringify_keys
    rotated_jkt = JitSecurityJwtThumbprintCalculator.calculate(rotated_jwk)
    stale_nonce_proof = JWT.encode(
      { "htm" => "POST",
        "htu" => endpoint,
        "iat" => Time.current.to_i,
        "jti" => SecureRandom.uuid,
        "nonce" => "stale-refresh-nonce", },
      rotated_private_key, "PS256", { "typ" => "dpop+jwt", "jwk" => rotated_jwk },
    )
    # RFC 9449 section 8: the nonce challenge asks the client to retry, so it must not consume the
    # client assertion; the retry below reuses it (adr/dpop-nonce-challenge-before-client-assertion.md).
    refresh_assertion = OidcClientAssertionJwt.issue(client_id: "base-app-ww", token_url: endpoint)
    refresh_assertion_jti = JWT.decode(refresh_assertion, nil, false).first.fetch("jti")
    post "/oauth/token", params: refresh_fields.merge(
      client_assertion: refresh_assertion,
    ), headers: { "DPoP" => stale_nonce_proof }

    assert_response :bad_request
    assert_equal "use_dpop_nonce", response.parsed_body.fetch("error")
    assert_not SecurityConsumedJti.exists?(
      purpose: SecurityConsumedJti::PURPOSES.fetch(:oidc_client_assertion),
      issuer: "base-app-ww",
      jti_digest: SecurityConsumedJti.digest_jti(refresh_assertion_jti),
    )
    refresh_nonce = response.headers.fetch("DPoP-Nonce")
    rotated_proof = JWT.encode(
      { "htm" => "POST",
        "htu" => endpoint,
        "iat" => Time.current.to_i,
        "jti" => SecureRandom.uuid,
        "nonce" => refresh_nonce, },
      rotated_private_key, "PS256", { "typ" => "dpop+jwt", "jwk" => rotated_jwk },
    )
    post "/oauth/token", params: refresh_fields.merge(
      client_assertion: refresh_assertion,
    ), headers: { "DPoP" => rotated_proof }

    assert_response :ok
    assert SecurityConsumedJti.exists?(
      purpose: SecurityConsumedJti::PURPOSES.fetch(:oidc_client_assertion),
      issuer: "base-app-ww",
      jti_digest: SecurityConsumedJti.digest_jti(refresh_assertion_jti),
    )
    assert_equal refresh, response.parsed_body.fetch("refresh_token")
    refreshed_claims, = JWT.decode(response.parsed_body.fetch("access_token"), nil, false)

    assert_equal rotated_jkt, refreshed_claims.fetch("cnf").fetch("jkt")
    root = ClientToken.find_by!(public_id: @transaction.browser_session_ref)
    OpAuthorityStopCommitter.stop_root(
      root:, cause: "revoke_others", principal_public_id: SUBJECT, authority_evidence_ref: "app-refresh-stop",
    )
    revoked_session_proof = JWT.encode(
      { "htm" => "POST", "htu" => endpoint, "iat" => Time.current.to_i, "jti" => SecureRandom.uuid },
      rotated_private_key, "PS256", { "typ" => "dpop+jwt", "jwk" => rotated_jwk },
    )
    post "/oauth/token", params: refresh_fields.merge(
      client_assertion: OidcClientAssertionJwt.issue(client_id: "base-app-ww", token_url: endpoint),
    ), headers: { "DPoP" => revoked_session_proof }

    assert_response :bad_request
    assert_equal "invalid_grant", response.parsed_body.fetch("error")
  end

  test "wrong verifier and redirect do not redeem a Base authorization code" do
    private_key = OpenSSL::PKey::RSA.generate(3_072)
    jwk = JWT::JWK.new(private_key.public_key).export.stringify_keys
    jkt = JitSecurityJwtThumbprintCalculator.calculate(jwk)
    verifier = Base64.urlsafe_encode64(SecureRandom.random_bytes(32), padding: false)
    code_challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
    ClientOidcAuthorizationPkceChallenge.find_by!(
      oidc_authorization_transaction_id: @transaction.id,
    ).update!(code_challenge: code_challenge)
    ClientOidcParContext.find_by!(transaction_id: @transaction.id).update!(dpop_jkt: jkt)
    finalized =
      with_access_token do
        VisaAppOidcAuthorizationResultFinalizer.call!(
          transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
        )
      end
    client = OidcClientRegistry.find!("base-app-ww")
    endpoint = OidcIssuer.token_endpoint("client")
    nonce = DpopNonceService.generate(resource_type: "client", jkt:, htm: "POST", htu: endpoint)
    proof = JWT.encode(
      {
        "htm" => "POST",
        "htu" => endpoint,
        "iat" => Time.current.to_i,
        "jti" => SecureRandom.uuid,
        "nonce" => nonce,
      },
      private_key,
      "PS256",
      { "typ" => "dpop+jwt", "jwk" => jwk },
    )
    wrong_verifier = Base64.urlsafe_encode64(SecureRandom.random_bytes(32), padding: false)
    invalid_verifier = OidcAuthorizationCodeRedemptionService.call(
      code: finalized.authorization_code, redirect_uri: @transaction.redirect_uri, client_id: "base-app-ww",
      code_verifier: wrong_verifier, client:, dpop_proof: proof, token_endpoint_uri: endpoint,
      request_method: "POST", expected_resource_type: "client",
    )
    invalid_redirect = OidcAuthorizationCodeRedemptionService.call(
      code: finalized.authorization_code, redirect_uri: "https://attacker.example/callback",
      client_id: "base-app-ww", code_verifier: verifier, client:, dpop_proof: "unused",
      token_endpoint_uri: endpoint, request_method: "POST", expected_resource_type: "client",
    )

    assert_equal "invalid_grant", invalid_verifier.error
    assert_equal "invalid_grant", invalid_redirect.error
    assert_nil @transaction.reload.authorization_grant_redeemed_at
    assert_predicate ClientOidcAuthorizationCode.find_by!(transaction_id: @transaction.id), :present?
  end

  test "token signing failure rolls back code redemption and grant creation" do
    private_key = OpenSSL::PKey::RSA.generate(3_072)
    jwk = JWT::JWK.new(private_key.public_key).export.stringify_keys
    jkt = JitSecurityJwtThumbprintCalculator.calculate(jwk)
    verifier = Base64.urlsafe_encode64(SecureRandom.random_bytes(32), padding: false)
    code_challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
    ClientOidcAuthorizationPkceChallenge.find_by!(
      oidc_authorization_transaction_id: @transaction.id,
    ).update!(code_challenge: code_challenge)
    ClientOidcParContext.find_by!(transaction_id: @transaction.id).update!(dpop_jkt: jkt)
    finalized =
      with_access_token do
        VisaAppOidcAuthorizationResultFinalizer.call!(
          transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
        )
      end
    client = OidcClientRegistry.find!("base-app-ww")
    endpoint = OidcIssuer.token_endpoint("client")
    nonce = DpopNonceService.generate(
      resource_type: "client", jkt: jkt, htm: "POST", htu: endpoint,
    )
    proof = JWT.encode(
      {
        "htm" => "POST",
        "htu" => endpoint,
        "iat" => Time.current.to_i,
        "jti" => SecureRandom.uuid,
        "nonce" => nonce,
      },
      private_key,
      "PS256",
      { "typ" => "dpop+jwt", "jwk" => jwk },
    )

    result =
      OidcIdTokenIssuer.stub(:call, nil) do
        OidcAuthorizationCodeRedemptionService.call(
          code: finalized.authorization_code, redirect_uri: @transaction.redirect_uri, client_id: "base-app-ww",
          code_verifier: verifier, client:, dpop_proof: proof, token_endpoint_uri: endpoint,
          request_method: "POST", expected_resource_type: "client",
        )
      end

    assert_equal "server_error", result.error
    assert_nil @transaction.reload.authorization_grant_redeemed_at
    assert_empty OpAppGrant.where(client_token_id: finalized.root_token.id, oidc_client_id: "base-app-ww")
    assert_predicate ClientOidcAuthorizationTransaction.includes(:authorization_code).find(@transaction.id)
      .authorization_code, :present?
  end

  %i(expired older current).each do |grant_history|
    test "App code retirement of a #{grant_history} grant on the same device" do
      private_key = OpenSSL::PKey::RSA.generate(3_072)
      jwk = JWT::JWK.new(private_key.public_key).export.stringify_keys
      jkt = JitSecurityJwtThumbprintCalculator.calculate(jwk)
      verifier = Base64.urlsafe_encode64(SecureRandom.random_bytes(32), padding: false)
      code_challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
      ClientOidcAuthorizationPkceChallenge.find_by!(
        oidc_authorization_transaction_id: @transaction.id,
      ).update!(code_challenge: code_challenge)
      ClientOidcParContext.find_by!(transaction_id: @transaction.id).update!(dpop_jkt: jkt)
      finalized =
        with_access_token do
          VisaAppOidcAuthorizationResultFinalizer.call!(
            transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
          )
        end
      client = OidcClientRegistry.find!("base-app-ww")
      endpoint = OidcIssuer.token_endpoint("client")
      deadline = (grant_history == :expired) ? 2.minutes.ago : 2.minutes.from_now
      auth_time = finalized.root_token.authentication_event_at
      auth_time -= 1.minute if grant_history == :older
      old_grant = OpAppGrant.create!(
        authentication_epoch: finalized.root_token.authentication_epoch,
        device_session_id: finalized.root_token.device_session_id,
        client_token_id: finalized.root_token.id,
        oidc_client_id: "base-app-ww",
        oidc_jti: SecureRandom.uuid,
        oidc_scope: "openid",
        oidc_auth_time: auth_time,
        oidc_acr: "aal2",
        oidc_amr: '["passkey"]',
        oidc_nonce: "old-login-nonce",
        oidc_access_token_max_expires_at: deadline,
        refresh_token_expires_at: deadline,
        dpop_jkt: jkt,
      )
      old_grant.issue_refresh_token! if grant_history != :expired
      nonce = DpopNonceService.generate(
        resource_type: "client", jkt: jkt, htm: "POST", htu: endpoint,
      )
      proof = JWT.encode(
        {
          "htm" => "POST",
          "htu" => endpoint,
          "iat" => Time.current.to_i,
          "jti" => SecureRandom.uuid,
          "nonce" => nonce,
        },
        private_key,
        "PS256",
        { "typ" => "dpop+jwt", "jwk" => jwk },
      )
      result = OidcAuthorizationCodeRedemptionService.call(
        code: finalized.authorization_code, redirect_uri: @transaction.redirect_uri, client_id: "base-app-ww",
        code_verifier: verifier, client:, dpop_proof: proof, token_endpoint_uri: endpoint,
        request_method: "POST", expected_resource_type: "client",
      )

      if grant_history == :current
        assert_equal "invalid_grant", result.error
        assert_not_predicate old_grant.reload, :revoked?
      else
        assert_predicate result, :success?, result.error_description
        assert_predicate old_grant.reload, :revoked?
        assert_equal 2, OpAppGrant.where(
          client_token_id: finalized.root_token.id, oidc_client_id: "base-app-ww",
        ).count
      end
    end
  end

  test "admits a new App session one below the active-session limit" do
    existing = Array.new(2) { ClientToken.create!(subject_public_id: SUBJECT, authentication_epoch: 0) }

    finalized =
      SecurityJwtAuthAccessTokenCodec.stub(:encode, "signed-browser-access-token") do
        VisaAppOidcAuthorizationResultFinalizer.call!(
          transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
        )
      end

    existing.each { |root| assert_predicate root.reload, :active? }
    assert_predicate finalized.root_token, :active?
    assert_equal 3, ClientToken.active_status.where(subject_public_id: SUBJECT).count
    assert_predicate @transaction.reload, :base_finalized?
  end

  test "at the App limit waits without issuance and stops only the selected session on continuation" do
    kept, selected = Array.new(3) { ClientToken.create!(subject_public_id: SUBJECT, authentication_epoch: 0) }

    pending = VisaAppOidcAuthorizationResultFinalizer.call!(
      transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
    )

    assert_instance_of VisaAppOidcAuthorizationResultFinalizer::PendingResolution, pending
    assert_predicate kept.reload, :active?
    assert_predicate selected.reload, :active?
    assert_not ClientOidcAuthorizationCode.exists?(transaction_id: @transaction.id)
    assert_not @transaction.reload.base_finalized?

    generation = @transaction.result_generation
    assert_raises(ArgumentError) do
      @transaction.prepare_result_delivery!(result_digest: Digest::SHA256.hexdigest("redelivery"))
    end
    assert_equal generation, @transaction.reload.result_generation

    finalized =
      SecurityJwtAuthAccessTokenCodec.stub(:encode, "signed-browser-access-token") do
        VisaAppOidcAuthorizationResultFinalizer.continue!(
          transaction: @transaction, binding: @binding, current_root: nil, selected_session_refs: [selected.public_id],
        )
      end

    assert_predicate kept.reload, :active?
    assert_predicate selected.reload, :revoked?
    assert_predicate finalized.root_token, :active?
    assert_predicate @transaction.reload, :base_finalized?
    assert_equal 3, ClientToken.active_status.where(subject_public_id: SUBJECT).count
    assert_equal 1, ClientOidcAuthorizationCode.where(transaction_id: @transaction.id).count
  end

  # The SameSite=Strict root is hidden on the cross-site initial result and visible on the
  # same-origin continuation; replacing it keeps the actor's session count unchanged.
  test "at the App limit a root of the same actor visible only at continuation is replaced" do
    own_root, = create_existing_root(SUBJECT)
    others = Array.new(2) { ClientToken.create!(subject_public_id: SUBJECT, authentication_epoch: 0) }
    VisaAppOidcAuthorizationResultFinalizer.call!(
      transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
    )

    finalized =
      with_access_token do
        VisaAppOidcAuthorizationResultFinalizer.continue!(
          transaction: @transaction, binding: @binding, current_root: own_root,
          selected_session_refs: [others.first.public_id],
        )
      end

    assert_not_equal own_root.id, finalized.root_token.id
    assert_not_nil own_root.reload.rotated_at
    assert_predicate finalized.root_token, :active?
    others.each { |root| assert_predicate root.reload, :active? }
    assert_equal 3, ClientToken.active_status.where(subject_public_id: SUBJECT, rotated_at: nil).count
    assert_equal "resolved", ClientOidcSessionResolution.find_by!(transaction_id: @transaction.id).status
    assert_predicate @transaction.reload, :base_finalized?
  end

  test "at the App limit a root of another actor visible at continuation is refused" do
    roots = Array.new(3) { ClientToken.create!(subject_public_id: SUBJECT, authentication_epoch: 0) }
    other_root, = create_existing_root("b" * 21)
    VisaAppOidcAuthorizationResultFinalizer.call!(
      transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
    )

    error =
      assert_raises(VisaAppOidcAuthorizationResultFinalizer::Refused) do
        VisaAppOidcAuthorizationResultFinalizer.continue!(
          transaction: @transaction, binding: @binding, current_root: other_root,
          selected_session_refs: [roots.first.public_id],
        )
      end

    assert_equal "browser_identity_changed", error.reason_code
    (roots + [other_root]).each { |root| assert_predicate root.reload, :active? }
    assert_equal "pending", ClientOidcSessionResolution.find_by!(transaction_id: @transaction.id).status
    assert_not @transaction.reload.base_finalized?
  end

  test "at the App limit a root of the same actor visible at cancellation still cancels" do
    own_root, = create_existing_root(SUBJECT)
    Array.new(2) { ClientToken.create!(subject_public_id: SUBJECT, authentication_epoch: 0) }
    VisaAppOidcAuthorizationResultFinalizer.call!(
      transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
    )

    assert_equal :cancelled, VisaAppOidcAuthorizationResultFinalizer.cancel!(
      transaction: @transaction, binding: @binding, current_root: own_root,
    )
    assert_predicate own_root.reload, :active?
    assert_nil own_root.rotated_at
    assert_equal "cancelled", ClientOidcSessionResolution.find_by!(transaction_id: @transaction.id).status
  end

  test "a verified App sign-in replaces an abandoned selection without ending any existing sessions" do
    host! ENV.fetch("PUBLIC_VISA_SERVICE_URL")
    https!
    finalizer = VisaAppOidcAuthorizationResultFinalizer
    roots = Array.new(3) { ClientToken.create!(subject_public_id: SUBJECT, authentication_epoch: 0) }
    old = @transaction
    old_binding = @binding
    finalizer.call!(transaction: old, binding: old_binding, result_payload: @payload, current_root: nil)

    replacement = create_authorized_result
    pending = finalizer.call!(
      transaction: replacement, binding: @result_binding, result_payload: @result_payload, current_root: nil,
    )

    assert_equal 1, pending.selections_required
    assert_predicate old.reload, :canceled?
    assert_equal "cancelled", ClientOidcSessionResolution.find_by!(transaction_id: old.id).status
    assert_equal "pending", ClientOidcSessionResolution.find_by!(transaction_id: replacement.id).status
    assert_raises(finalizer::Superseded) do
      finalizer.continue!(
        transaction: old, binding: old_binding, current_root: nil, selected_session_refs: [roots.first.public_id],
      )
    end
    BaseAuthAdmissionCoordinator.stub(:validate_result_browser_binding!, old_binding) do
      get visa_app_sign_in_resolution_path(transaction_ref: old.transaction_id),
          headers: { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }

      assert_response :gone
      assert_nil response.location
      assert_includes response.body, I18n.t("visa.app.sign.in.resolution.superseded", locale: I18n.default_locale)
    end
    roots.each { |root| assert_predicate root.reload, :active? }
    assert_not ClientOidcAuthorizationCode.exists?(transaction_id: old.id)

    selected = roots.first
    selection = Digest::SHA256.hexdigest("#{replacement.transaction_id}:#{selected.public_id}")
    BaseAuthAdmissionCoordinator.stub(:validate_result_browser_binding!, @result_binding) do
      SecurityJwtAuthAccessTokenCodec.stub(:encode, "signed-browser-access-token") do
        post visa_app_sign_in_resolution_path, params: {
          transaction_ref: replacement.transaction_id, sessions: [selection],
        }
      end
    end

    assert_response :see_other
    callback = URI.parse(response.location)

    assert_equal "/oidc/callback", callback.path
    parameters = URI.decode_www_form(callback.query).to_h

    assert_equal replacement.state, parameters.fetch("state")
    assert_equal Digest::SHA256.digest(parameters.fetch("code")),
                 ClientOidcAuthorizationCode.find_by!(transaction_id: replacement.id).code_digest
    assert_predicate selected.reload, :revoked?
    (roots - [selected]).each { |root| assert_predicate root.reload, :active? }
  end

  test "an expired selection is retired when a new verified App sign-in arrives" do
    finalizer = VisaAppOidcAuthorizationResultFinalizer
    Array.new(3) { ClientToken.create!(subject_public_id: SUBJECT, authentication_epoch: 0) }
    finalizer.call!(transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil)
    expired = ClientOidcSessionResolution.find_by!(transaction_id: @transaction.id)
    expired.update!(expires_at: ClientOidcSessionResolution.database_now)

    replacement = create_authorized_result
    pending = finalizer.call!(
      transaction: replacement, binding: @result_binding, result_payload: @result_payload, current_root: nil,
    )

    assert_equal 1, pending.selections_required
    assert_equal "expired", expired.reload.status
    assert_equal "pending", ClientOidcSessionResolution.find_by!(transaction_id: replacement.id).status
  end

  test "a foreign or missing session choice at the App limit leaves all roots active" do
    own_roots = Array.new(3) { ClientToken.create!(subject_public_id: SUBJECT, authentication_epoch: 0) }
    foreign = ClientToken.create!(subject_public_id: "b" * 21, authentication_epoch: 0)
    VisaAppOidcAuthorizationResultFinalizer.call!(
      transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
    )

    [foreign.public_id, nil].each do |choice|
      assert_raises(VisaAppOidcAuthorizationResultFinalizer::Refused) do
        VisaAppOidcAuthorizationResultFinalizer.continue!(
          transaction: @transaction, binding: @binding, current_root: nil, selected_session_refs: Array(choice),
        )
      end
    end

    (own_roots + [foreign]).each { |root| assert_predicate root.reload, :active? }
    assert_not @transaction.reload.base_finalized?
    assert_not ClientOidcAuthorizationCode.exists?(transaction_id: @transaction.id)
  end

  test "a stop is rolled back when issuing the replacement App browser token fails" do
    kept, selected = Array.new(3) { ClientToken.create!(subject_public_id: SUBJECT, authentication_epoch: 0) }
    VisaAppOidcAuthorizationResultFinalizer.call!(
      transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
    )

    assert_raises(VisaAppOidcAuthorizationResultFinalizer::Refused) do
      SecurityJwtAuthAccessTokenCodec.stub(:encode, nil) do
        VisaAppOidcAuthorizationResultFinalizer.continue!(
          transaction: @transaction, binding: @binding, current_root: nil, selected_session_refs: [selected.public_id],
        )
      end
    end

    assert_predicate selected.reload, :active?
    assert_predicate kept.reload, :active?
    assert_equal 3, ClientToken.where(subject_public_id: SUBJECT).count
    assert_not @transaction.reload.base_finalized?
    assert_not ClientOidcAuthorizationCode.exists?(transaction_id: @transaction.id)
  end

  test "an expired App choice cannot stop a different session when capacity is still full" do
    retained, expiring = Array.new(3) { ClientToken.create!(subject_public_id: SUBJECT, authentication_epoch: 0) }
    VisaAppOidcAuthorizationResultFinalizer.call!(
      transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
    )
    expiring.update!(discard_at: ClientToken.database_now)
    newer = ClientToken.create!(subject_public_id: SUBJECT, authentication_epoch: 0)

    assert_raises(VisaAppOidcAuthorizationResultFinalizer::Refused) do
      VisaAppOidcAuthorizationResultFinalizer.continue!(
        transaction: @transaction, binding: @binding, current_root: nil, selected_session_refs: [expiring.public_id],
      )
    end

    assert_predicate retained.reload, :active?
    assert_predicate newer.reload, :active?
    assert_predicate expiring.reload, :expired?
    assert_not expiring.revoked?
    assert_not ClientOidcAuthorizationCode.exists?(transaction_id: @transaction.id)
  end

  test "continues without stopping another App session after an existing session expires" do
    retained, expiring = Array.new(3) { ClientToken.create!(subject_public_id: SUBJECT, authentication_epoch: 0) }
    VisaAppOidcAuthorizationResultFinalizer.call!(
      transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
    )
    expiring.update!(discard_at: ClientToken.database_now)

    finalized =
      SecurityJwtAuthAccessTokenCodec.stub(:encode, "signed-browser-access-token") do
        VisaAppOidcAuthorizationResultFinalizer.continue!(
          transaction: @transaction, binding: @binding, current_root: nil, selected_session_refs: [],
        )
      end

    assert_predicate retained.reload, :active?
    assert_predicate expiring.reload, :expired?
    assert_not expiring.revoked?
    assert_predicate finalized.root_token, :active?
    assert_predicate @transaction.reload, :base_finalized?
  end

  test "cancelling the waiting App sign-in leaves existing sessions active and cannot be continued" do
    host! ENV.fetch("PUBLIC_VISA_SERVICE_URL")
    https!
    kept, selected = Array.new(3) { ClientToken.create!(subject_public_id: SUBJECT, authentication_epoch: 0) }
    VisaAppOidcAuthorizationResultFinalizer.call!(
      transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
    )

    BaseAuthAdmissionCoordinator.stub(:validate_result_browser_binding!, @binding) do
      delete visa_app_sign_in_resolution_path, params: { transaction_ref: @transaction.transaction_id }
    end

    assert_response :see_other
    callback = URI.parse(response.location)
    parameters = URI.decode_www_form(callback.query).to_h

    assert_equal "/oidc/callback", callback.path
    assert_equal "access_denied", parameters.fetch("error")
    assert_equal @transaction.state, parameters.fetch("state")
    assert_equal OidcIssuer.for_resource_type("client"), parameters.fetch("iss")
    assert_not parameters.key?("code")

    assert_raises(VisaAppOidcAuthorizationResultFinalizer::Refused) do
      VisaAppOidcAuthorizationResultFinalizer.continue!(
        transaction: @transaction, binding: @binding, current_root: nil, selected_session_refs: [selected.public_id],
      )
    end
    assert_predicate kept.reload, :active?
    assert_predicate selected.reload, :active?
    assert_not @transaction.reload.base_finalized?
    assert_not ClientOidcAuthorizationCode.exists?(transaction_id: @transaction.id)
  end

  test "App resolution form resumes the same authorization and returns the stored callback code" do
    host! ENV.fetch("PUBLIC_VISA_SERVICE_URL")
    https!
    roots = Array.new(3) { ClientToken.create!(subject_public_id: SUBJECT, authentication_epoch: 0) }
    VisaAppOidcAuthorizationResultFinalizer.call!(
      transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
    )

    BaseAuthAdmissionCoordinator.stub(:validate_result_browser_binding!, @binding) do
      get visa_app_sign_in_resolution_path(transaction_ref: @transaction.transaction_id),
          headers: { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }

      assert_response :success
      assert_select "input[type=radio][name='sessions[]']", 3
      chosen = css_select("input[type=radio]").first["value"]
      selected =
        roots.find do |root|
          Digest::SHA256.hexdigest("#{@transaction.transaction_id}:#{root.public_id}") == chosen
        end

      assert selected
      SecurityJwtAuthAccessTokenCodec.stub(:encode, "signed-browser-access-token") do
        post visa_app_sign_in_resolution_path, params: {
          transaction_ref: @transaction.transaction_id, sessions: [chosen],
        }
      end

      assert_response :see_other
      callback = URI.parse(response.location)

      assert_equal "/oidc/callback", callback.path
      parameters = URI.decode_www_form(callback.query).to_h

      assert_equal @transaction.state, parameters.fetch("state")
      assert_equal OidcIssuer.for_resource_type("client"), parameters.fetch("iss")
      assert_equal Digest::SHA256.digest(parameters.fetch("code")),
                   ClientOidcAuthorizationCode.find_by!(transaction_id: @transaction.id).code_digest
      assert_predicate selected.reload, :revoked?
      (roots - [selected]).each { |root| assert_predicate root.reload, :active? }
    end
  end

  test "an account stop committed after authentication prevents the waiting selection" do
    roots = Array.new(3) { ClientToken.create!(subject_public_id: SUBJECT, authentication_epoch: 0) }
    VisaAppOidcAuthorizationResultFinalizer.call!(
      transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
    )
    OpAppGovernanceRevocationReceipt.create!(
      command_id: SecureRandom.uuid, issuer: "https://governance.example.test", command_digest: Digest::SHA256.digest("stop"),
      command: { "sub" => "cli_#{SUBJECT}",
                 "scope" => "all_sessions",
                 "realm" => "app",
                 "actor" => "cli_#{SUBJECT}",
                 "reason" => "sign_risk", },
      committed_at: ClientToken.database_now,
    )

    assert_raises(VisaAppOidcAuthorizationResultFinalizer::Refused) do
      VisaAppOidcAuthorizationResultFinalizer.continue!(
        transaction: @transaction, binding: @binding, current_root: nil, selected_session_refs: [roots.first.public_id],
      )
    end
    roots.each { |root| assert_predicate root.reload, :active? }
    assert_not ClientOidcAuthorizationCode.exists?(transaction_id: @transaction.id)
  end

  test "an App principal cutoff committed after initial admission prevents the waiting selection" do
    roots = Array.new(3) { ClientToken.create!(subject_public_id: SUBJECT, authentication_epoch: 0) }
    VisaAppOidcAuthorizationResultFinalizer.call!(
      transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
    )
    OpAuthorityStopCommitter.stop_principal(
      realm: "app", roots: [], cause: "identity_stop", principal_public_id: SUBJECT,
      authority_evidence_ref: "app-pending-cutoff", cutoff_epoch: 8,
    )

    error =
      assert_raises(VisaAppOidcAuthorizationResultFinalizer::Refused) do
        VisaAppOidcAuthorizationResultFinalizer.continue!(
          transaction: @transaction, binding: @binding, current_root: nil,
          selected_session_refs: roots.first(2).map(&:public_id),
        )
      end

    assert_equal "authentication_precedes_account_stop", error.reason_code
    assert roots.all?(&:active?)
    assert_not ClientOidcAuthorizationCode.exists?(transaction_id: @transaction.id)
  end

  test "at the App model ceiling only the two explicitly selected sessions are stopped" do
    roots = Array.new(4) { ClientToken.create!(subject_public_id: SUBJECT, authentication_epoch: 0) }
    pending = VisaAppOidcAuthorizationResultFinalizer.call!(
      transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
    )

    assert_equal 2, pending.selections_required
    assert_raises(VisaAppOidcAuthorizationResultFinalizer::Refused) do
      VisaAppOidcAuthorizationResultFinalizer.continue!(
        transaction: @transaction, binding: @binding, current_root: nil, selected_session_refs: [roots.first.public_id],
      )
    end
    roots.each { |root| assert_predicate root.reload, :active? }

    SecurityJwtAuthAccessTokenCodec.stub(:encode, "signed-browser-access-token") do
      VisaAppOidcAuthorizationResultFinalizer.continue!(
        transaction: @transaction, binding: @binding, current_root: nil,
        selected_session_refs: roots.first(2).map(&:public_id),
      )
    end

    roots.first(2).each { |root| assert_predicate root.reload, :revoked? }
    roots.last(2).each { |root| assert_predicate root.reload, :active? }
    assert_equal 3, ClientToken.active_status.where(subject_public_id: SUBJECT).count
    assert_predicate @transaction.reload, :base_finalized?
  end

  private

  def base_sign_in_fapi_headers(key, jwk, method, path)
    url = "https://#{host}#{path}"
    proof = JWT.encode(
      { htm: method, htu: url, iat: Time.current.to_i, jti: SecureRandom.uuid },
      key, "PS256", { typ: "dpop+jwt", jwk: },
    )
    { "DPoP" => proof, "X-Client-Assertion" => OidcClientAssertionJwt.issue(client_id: "base-app-ww", token_url: url) }
  end

  def arrange_delivery(realm, authorization, admission, payload, reservations)
    FeatureFlags.stub(:enabled?, ->(name) { name == :base_sign_in_completion_available }) do
      VisaAppOidcAuthorizationResultFinalizer.call!(
        transaction: authorization, binding: admission, result_payload: payload, current_root: nil,
      )
    end
    reservation = reservations.find_by!(authorization_transaction_id: authorization.id)
    writer = BaseSignInReservationWriter.new(realm:)
    completion = PublicId.generate
    authority = { reference: reservation.public_id, sender_thumbprint: reservation.sender_thumbprint, completion: }
    writer.activate!(**authority, revision: 0)
    committed = writer.disposition!(**authority, base_outcome: "committed", receipt: completion)

    assert_equal committed, writer.disposition!(**authority, base_outcome: "committed", receipt: completion)
    [writer, authority, committed]
  end

  def assert_delivery_browser!(committed, host_key, route, nonce, consumptions, callback)
    reset!
    host = ENV.fetch(host_key)
    host!(host)
    https!
    path = committed.fetch(:delivery)
    navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document", "Sec-Fetch-User" => "?1" }
    get(path, headers: navigation)

    assert_response :forbidden
    install_delivery_session_cookie(nonce, host)
    locator = URI.decode_www_form(URI(path).query).to_h.fetch("reference")
    controller =
      (route == :visa_app_sign_in_session_delivery_path) ? Visa::App::Sign::In::SessionDeliveriesController :
           Visa::Org::Sign::In::SessionDeliveriesController
    with_delivery_forgery_protection(controller) do
      get(path, headers: navigation)

      assert_response :ok
      origin = URI(callback).origin

      assert_includes response.headers.fetch("Content-Security-Policy"), "form-action 'self' #{origin}"
      assert_not response.cookies.key?(AuthenticationCookieName.refresh)
      assert_empty consumptions.all
      deliver_with_forgery_protection!(public_send(route), locator, consumptions)
    end

    assert_delivery_response!(callback, consumptions)
    post(public_send(route), params: { reference: locator }, headers: { "Sec-Fetch-Site" => "same-origin" })

    assert_response :forbidden
    assert_not response.cookies.key?(AuthenticationCookieName.refresh)
    assert_equal 1, consumptions.count
  end

  def with_delivery_forgery_protection(controller)
    previous = controller.allow_forgery_protection
    controller.allow_forgery_protection = true
    yield
  ensure
    controller.allow_forgery_protection = previous
  end

  def install_delivery_session_cookie(nonce, host)
    key = Rails.application.config.session_options.fetch(:key)
    request.cookie_jar.signed_or_encrypted[key] = {
      value: { "session_id" => SecureRandom.hex(16), BaseAdmissionBrowserBinding::BROWSER_NONCE_SESSION_KEY => nonce },
    }
    cookie = Rack::Utils.escape(request.cookie_jar[key])
    cookies.merge("#{key}=#{cookie}; Path=/; Secure", URI("https://#{host}"))
  end

  def deliver_with_forgery_protection!(path, locator, consumptions)
    token = Nokogiri::HTML(response.body).at_css('input[name="authenticity_token"]')["value"]
    headers = { "Sec-Fetch-Site" => "same-origin" }
    post(path, params: { reference: locator }, headers:)

    assert_response :unprocessable_content
    assert_empty consumptions.all
    post(path, params: { reference: locator, authenticity_token: token }, headers:)
  end

  def assert_delivery_response!(callback, consumptions)
    assert_response :see_other
    assert_equal "/sign/in/arrival", URI(response.location).path
    assert_equal URI(callback).host, URI(response.location).host
    assert response.cookies.key?(AuthenticationCookieName.refresh)
    assert response.cookies.key?(AuthenticationCookieName.access)
    assert_equal 1, consumptions.count
  end

  def reserve_pending_app!
    FeatureFlags.stub(:enabled?, ->(name) { name == :base_sign_in_completion_available }) do
      result = VisaAppOidcAuthorizationResultFinalizer.call!(
        transaction: @transaction, binding: @binding, result_payload: @payload, current_root: nil,
      )
      OpBaseAppSignInReservation.find_by!(public_id: result.authorization_code.delete_prefix("p_"))
    end
  end

  def new_store_connection
    @namespace = Umaxica::Valkey::Namespaces.admission(
      suite_run_id: "visa-result-#{SecureRandom.hex(8)}",
      worker_id: "w0",
      test_id: name,
    )
    Umaxica::Valkey::Connection.new(
      url: Umaxica::Valkey::Settings.current.auth_state.url,
      namespace: @namespace,
    )
  end

  def authenticated_at_for(transaction)
    value = transaction.reload.authenticated_at

    assert_not_nil value, "authorized result should retain its authentication time"
    value
  end

  def create_authorized_result(method: "passkey", intent: "sign_in")
    transaction = create_authorization_transaction(intent:)
    binding, admitted = create_authenticated_admission(transaction, method:)
    issue_and_consume_result(transaction, binding, admitted, method:)
    transaction
  end

  def create_authorized_org_result(state: random_base64url(32), nonce: random_base64url(32), dpop_jkt: "B" * 43,
                                   intent: "sign_in", subject: ORG_SUBJECT)
    transaction = create_org_authorization_transaction(state:, nonce:, dpop_jkt:, intent:)
    binding, admitted = create_authenticated_org_admission(transaction)
    admitted.record_passkey_evidence!(subject_ref: subject, authentication_epoch: 7)
    issuance = issue_org_result(transaction, admitted, subject:)
    admitted.complete!
    payload = consume_org_result(issuance, transaction)

    [transaction, binding, payload]
  end

  def create_org_authorization_transaction(state:, nonce:, dpop_jkt:, intent:)
    client = OidcClientRegistry.find!("base-org-ww")
    transaction = OidcAuthorizationTransactionCoordinator.issue!(
      surface: "org", intent:, params: {
        client_id: client.client_id,
        redirect_uri: client.redirect_uris_by_realm.fetch("operator").first,
        response_type: "code",
        scope: "openid",
        state:,
        nonce:,
        code_challenge: random_base64url(32),
        code_challenge_method: "S256",
      },
    ).transaction
    OperatorOidcParContext.create!(
      transaction_id: transaction.id, issuer: OidcIssuer.for_resource_type("operator"), realm: "org",
      dpop_jkt:, prompt: "omitted", max_age: -1, browser_digest: SecureRandom.random_bytes(32),
    )

    transaction
  end

  def create_authenticated_org_admission(transaction)
    auth_session, raw_sid = OperatorAuthCeremonySession.issue!
    browser_nonce = @org_browser_nonce = random_base64url(32)
    handoff = BaseAuthAdmissionCoordinator.issue_handoff!(
      transaction:, base_browser_nonce: browser_nonce, base_token: nil, store: @store,
    )
    binding = OperatorAuthAdmissionBinding.find_by!(entry_ref: handoff.reference)
    binding.attach_auth_session!(auth_session:, confirmation_ref: SecureRandom.uuid)
    binding.confirm_base!(
      base_token: nil,
      browser_digest: AuthAdmissionBinding.browser_digest(
        surface: "org", entry_ref: binding.entry_ref, nonce: browser_nonce,
      ),
    )
    admitted, = OperatorAuthCeremonySession.rotate_and_admit!(
      admission_purpose: "authentication_handoff", previous_raw_sid: raw_sid,
      authorization_transaction_ref: transaction.transaction_id, expires_at: binding.curfew_at,
    )
    binding.redeem!(auth_session:, admitted_auth_session: admitted)
    [binding, admitted]
  end

  def issue_org_result(transaction, admitted, subject:)
    authentication_method = BaseAppFapiAuthenticationProfile::OIDC_METHODS.fetch("passkey")
    BaseAuthAdmissionCoordinator.register_result_and_issue!(
      surface: "org", login_challenge: transaction.login_challenge,
      actor: Data.define(:public_id).new(subject), session_ref: admitted.sid_digest,
      auth_method: authentication_method,
      acr: BaseAppFapiAuthenticationProfile::ASSURANCE.fetch(authentication_method),
      authentication_event_at: admitted.authentication_event_at,
      ceremony_session_ref: admitted.sid_digest, store: @store,
    )
  end

  def consume_org_result(issuance, transaction)
    BaseAuthAdmissionCoordinator.consume_result_reference!(
      reference: issuance.reference, surface: "org", transaction_ref: transaction.transaction_id,
      expected_intent: transaction.intent, store: @store,
    )
  end

  def create_authorization_transaction(intent: "sign_in")
    config = OidcClientRegistry.find!("base-app-ww")
    redirect_uri = config.redirect_uris_by_realm.fetch("client").first
    params = {
      client_id: config.client_id,
      redirect_uri: redirect_uri,
      response_type: "code",
      scope: "openid",
      state: random_base64url(32),
      nonce: random_base64url(32),
      code_challenge: random_base64url(32),
      code_challenge_method: "S256",
    }
    transaction = OidcAuthorizationTransactionCoordinator.issue!(
      surface: "app", intent:, params:,
    ).transaction
    ClientOidcParContext.create!(
      transaction_id: transaction.id,
      issuer: OidcIssuer.for_resource_type("client"),
      realm: "app",
      dpop_jkt: "A" * 43,
      prompt: "omitted",
      max_age: -1,
      browser_digest: SecureRandom.random_bytes(32),
    )
    transaction
  end

  def create_authenticated_admission(transaction, method: "passkey")
    original_auth_session, original_sid = ClientAuthCeremonySession.issue!
    browser_nonce = @app_browser_nonce = random_base64url(32)
    handoff = BaseAuthAdmissionCoordinator.issue_handoff!(
      transaction:, base_browser_nonce: browser_nonce, base_token: nil, store: @store,
    )
    binding = ClientAuthAdmissionBinding.find_by!(entry_ref: handoff.reference)
    binding.attach_auth_session!(auth_session: original_auth_session, confirmation_ref: SecureRandom.uuid)
    binding.confirm_base!(
      base_token: nil,
      browser_digest: AuthAdmissionBinding.browser_digest(
        surface: "app", entry_ref: binding.entry_ref, nonce: browser_nonce,
      ),
    )
    admitted, = ClientAuthCeremonySession.rotate_and_admit!(
      admission_purpose: "authentication_handoff",
      previous_raw_sid: original_sid,
      authorization_transaction_ref: transaction.transaction_id,
      expires_at: binding.curfew_at,
    )
    binding.redeem!(auth_session: original_auth_session, admitted_auth_session: admitted)
    admitted.record_authentication_evidence!(
      method:, subject_ref: SUBJECT, authentication_epoch: 7,
    )
    [binding, admitted]
  end

  def issue_and_consume_result(transaction, binding, admitted, method: "passkey")
    oidc_method = BaseAppFapiAuthenticationProfile::OIDC_METHODS.fetch(method)
    result = BaseAuthAdmissionCoordinator.register_result_and_issue!(
      surface: "app",
      login_challenge: transaction.login_challenge,
      actor: Data.define(:public_id).new(SUBJECT),
      session_ref: admitted.sid_digest,
      auth_method: oidc_method,
      acr: BaseAppFapiAuthenticationProfile::ASSURANCE.fetch(oidc_method),
      authentication_event_at: admitted.authentication_event_at,
      ceremony_session_ref: admitted.sid_digest,
      store: @store,
    )
    admitted.complete!
    @result_binding = binding
    @result_payload = BaseAuthAdmissionCoordinator.consume_result_reference!(
      reference: result.reference,
      surface: "app",
      transaction_ref: transaction.transaction_id,
      expected_intent: transaction.intent,
      store: @store,
    )
    @result_issuance = result
  end

  def create_existing_root(subject)
    token = ClientToken.create!(subject_public_id: subject, authentication_epoch: 0)
    refresh_token, verifier = ClientToken.generate_refresh_token(public_id: token.public_id)
    token.update!(refresh_token_digest: ClientToken.digest_refresh_token(verifier))
    [token, refresh_token]
  end

  def with_access_token(&)
    SecurityJwtAuthAccessTokenCodec.stub(:encode, "signed-browser-access-token", &)
  end

  def random_base64url(bytes)
    Base64.urlsafe_encode64(SecureRandom.random_bytes(bytes), padding: false)
  end
end
