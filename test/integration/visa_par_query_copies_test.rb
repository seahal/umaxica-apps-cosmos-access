# frozen_string_literal: true

require "test_helper"

class VisaParQueryCopiesTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = []

  NAVIGATION = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }.freeze

  setup do
    ClientOidcAuthorizationTransactionStatus.ensure_defaults!
    OperatorOidcAuthorizationTransactionStatus.ensure_defaults!
    ClientAuthAdmissionBindingStatus.ensure_defaults!
    OperatorAuthAdmissionBindingStatus.ensure_defaults!
    ClientAuthCeremonySessionStatus.ensure_defaults!
    OperatorAuthCeremonySessionStatus.ensure_defaults!
  end

  {
    "app" => ["client", ClientOidcPushedRequest, ClientOidcParReceipt, ClientOidcAuthorizationTransaction],
    "org" => ["operator", OperatorOidcPushedRequest, OperatorOidcParReceipt, OperatorOidcAuthorizationTransaction],
  }.each do |realm, (resource_type, request_model, receipt_model, transaction_model)|
    test "#{realm} accepts bare PAR references and matching query copies without replacing pushed values" do
      host! OidcIssuer.host_for_resource_type(resource_type)
      https!

      [nil, "openid profile", "profile openid"].each do |scope|
        pending, query = push_request(realm, resource_type, request_model)
        if scope
          query += [["response_type", "code"], ["scope", scope], ["redirect_uri", pending.redirect_uri]]
        end

        authorize(query)

        assert_response :see_other
        follow_bootstrap if receipt_model.find_by(reference_digest: pending.reference_digest).nil?

        handoff = response.location

        assert_equal "/ceremony", URI(handoff).path
        receipt = receipt_model.find_by!(reference_digest: pending.reference_digest)
        transaction = transaction_model.find(receipt.transaction_id)

        assert_equal pending.scope, transaction.scope
        assert_equal pending.redirect_uri, transaction.redirect_uri
        assert_equal pending.state, transaction.state
        assert_equal pending.nonce, transaction.nonce
        assert_equal "code", transaction.response_type
        assert_not request_model.exists?(pending.id)

        authorize(query)

        assert_redirected_to handoff
        authorize(query.to_h.except("scope").to_a + [["scope", "openid email"]])

        assert_response :bad_request
      end
    end

    test "#{realm} refuses malformed or mismatched PAR queries without burning the reference" do
      host! OidcIssuer.host_for_resource_type(resource_type)
      https!

      # Each pass starts with a fresh browser, then checks the same cases with the echoed nonce.
      [false, true].each do |bound|
        if bound
          _, query = push_request(realm, resource_type, request_model)
          authorize(query)
          follow_bootstrap
        end

        pending, query = push_request(realm, resource_type, request_model)
        assert_no_difference [-> { receipt_model.count }, -> { transaction_model.count }] do
          invalid_queries(query, pending.redirect_uri).each do |invalid|
            authorize(invalid)

            assert_response :bad_request
            assert_nil response.location
            assert request_model.exists?(pending.id)
          end
        end

        authorize(query + [["scope", "profile openid"]])

        assert_response :see_other
        follow_bootstrap unless bound

        assert_equal "/ceremony", URI(response.location).path
        assert_not request_model.exists?(pending.id)
        reset!
        host! OidcIssuer.host_for_resource_type(resource_type)
        https!
      end
    end
  end

  test "the refusal names parameters that are not part of the pushed request" do
    host! OidcIssuer.host_for_resource_type("client")
    https!
    pending, query = push_request("app", "client", ClientOidcPushedRequest)

    authorize(query + [["state", "outside"], ["nonce", "outside"]])

    assert_response :bad_request
    assert_equal I18n.t("visa.authorization_request.unexpected_parameters", names: "nonce", locale: :ja),
                 response.body
    assert_not_includes response.body, "outside"
    assert ClientOidcPushedRequest.exists?(pending.id)
  end

  test "the refusal does not echo parameter names outside the reportable pattern" do
    host! OidcIssuer.host_for_resource_type("client")
    https!
    pending, query = push_request("app", "client", ClientOidcPushedRequest)

    authorize(query + [["<script>", "x"], ["state", "outside"]])

    assert_response :bad_request
    assert_equal I18n.t("visa.authorization_request.invalid", locale: :ja), response.body
    assert_not_includes response.body, "<script>"
    assert_not_includes response.body, "outside"
    assert ClientOidcPushedRequest.exists?(pending.id)
  end

  test "the refusal explains an unusable request_uri" do
    host! OidcIssuer.host_for_resource_type("client")
    https!
    _, query = push_request("app", "client", ClientOidcPushedRequest)
    unknown = query.to_h.merge(
      "request_uri" => "#{OidcPushedAuthorizationRequestCoordinator::REQUEST_URI_PREFIX}#{SecureRandom.urlsafe_base64(32)}",
    )

    authorize(unknown.to_a)

    assert_response :bad_request
    assert_equal I18n.t("visa.authorization_request.request_uri_invalid", locale: :ja), response.body
  end

  {
    "app" => ["client", ClientOidcPushedRequest, ClientOidcParReceipt, ClientOidcAuthorizationTransaction],
    "org" => ["operator", OperatorOidcPushedRequest, OperatorOidcParReceipt, OperatorOidcAuthorizationTransaction],
  }.each do |realm, (resource_type, request_model, receipt_model, transaction_model)|
    test "#{realm} ignores a query state when the pushed request omitted state" do
      host! OidcIssuer.host_for_resource_type(resource_type)
      https!

      # The second pass repeats the case after the browser has echoed the Visa nonce.
      [false, true].each do |bound|
        if bound
          _, setup_query = push_request(realm, resource_type, request_model)
          authorize(setup_query)
          follow_bootstrap
        end

        pending, query = push_request(realm, resource_type, request_model)
        pending.update!(state: "")
        outside = "query-only-state"

        authorize(query + [["state", outside]])

        assert_response :see_other
        follow_bootstrap if receipt_model.find_by(reference_digest: pending.reference_digest).nil?

        assert_equal "/ceremony", URI(response.location).path
        assert_not_includes response.location, outside
        receipt = receipt_model.find_by!(reference_digest: pending.reference_digest)
        transaction = transaction_model.find(receipt.transaction_id)

        assert_equal "", transaction.state
        assert_equal pending.nonce, transaction.nonce
        assert_not request_model.exists?(pending.id)
        reset!
        host! OidcIssuer.host_for_resource_type(resource_type)
        https!
      end
    end
  end

  test "a query state that matches the pushed state is not adopted as a replacement" do
    host! OidcIssuer.host_for_resource_type("client")
    https!
    pending, query = push_request("app", "client", ClientOidcPushedRequest)

    authorize(query + [["state", pending.state]])

    assert_response :see_other
    follow_bootstrap

    receipt = ClientOidcParReceipt.find_by!(reference_digest: pending.reference_digest)
    transaction = ClientOidcAuthorizationTransaction.find(receipt.transaction_id)

    assert_equal pending.state, transaction.state
  end

  test "a query state that disagrees with the pushed state is named and does not burn the reference" do
    host! OidcIssuer.host_for_resource_type("client")
    https!
    pending, query = push_request("app", "client", ClientOidcPushedRequest)

    authorize(query + [["state", "different-state"]])

    assert_response :bad_request
    assert_nil response.location
    assert_equal I18n.t("visa.authorization_request.unexpected_parameters", names: "state", locale: :ja),
                 response.body
    assert_not_includes response.body, "different-state"
    assert_not_includes response.body, pending.state
    assert ClientOidcPushedRequest.exists?(pending.id)

    authorize(query)

    assert_response :see_other
  end

  test "a mismatched scope copy is named and an empty or repeated state is refused without a value" do
    host! OidcIssuer.host_for_resource_type("client")
    https!
    pending, query = push_request("app", "client", ClientOidcPushedRequest)

    authorize(query + [["scope", "openid"]])

    assert_response :bad_request
    assert_equal I18n.t("visa.authorization_request.unexpected_parameters", names: "scope", locale: :ja),
                 response.body
    assert ClientOidcPushedRequest.exists?(pending.id)

    authorize(query + [["state", ""]])

    assert_response :bad_request
    assert_equal I18n.t("visa.authorization_request.invalid", locale: :ja), response.body
    assert_not_includes response.body, pending.state

    authorize(query + [["state", pending.state], ["state", pending.state]])

    assert_response :bad_request
    assert_equal I18n.t("visa.authorization_request.invalid", locale: :ja), response.body
    assert_not_includes response.body, pending.state
    assert ClientOidcPushedRequest.exists?(pending.id)
  end

  test "a malformed query without extra parameters keeps the generic refusal" do
    host! OidcIssuer.host_for_resource_type("client")
    https!
    _, query = push_request("app", "client", ClientOidcPushedRequest)

    authorize(query + query.take(1))

    assert_response :bad_request
    assert_equal I18n.t("visa.authorization_request.invalid", locale: :ja), response.body
  end

  private

  def authorize(query)
    get("/oauth/authorize?#{URI.encode_www_form(query)}", headers: NAVIGATION)
  end

  def follow_bootstrap
    bootstrap = URI(response.location)

    assert_equal ["ticket"], URI.decode_www_form(bootstrap.query).map(&:first)
    get(bootstrap.request_uri, headers: NAVIGATION)

    assert_response :see_other
  end

  def invalid_queries(query, redirect_uri)
    invalid_copies = [
      ["response_type", "id_token"], ["redirect_uri", "#{redirect_uri}/"],
      ["scope", "openid profile email"], ["scope", "openid"],
      ["scope", "openid openid profile"], ["scope", "openid  profile"], ["scope", "openid profile "],
      ["scope", "openid\tprofile"], ["unknown", "value"],
      ["cancellation_ref", "value"], ["switch_handoff", "value"],
    ]
    copies = [["response_type", "code"], ["scope", "openid profile"], ["redirect_uri", redirect_uri]]
    [query.take(1), query.drop(1), query + query.take(1), query + query.drop(1)] +
      invalid_copies.map { |pair| query + [pair] } +
      copies.flat_map { |name, value| [query + [[name, ""]], query + [[name, value], [name, value]]] }
  end

  def push_request(realm, resource_type, request_model)
    reference = SecureRandom.urlsafe_base64(32)
    now = request_model.database_now
    client = OidcClientRegistry.find!("base-#{realm}-ww")
    pending = request_model.create!(
      reference_digest: Digest::SHA256.digest(reference), issuer: OidcIssuer.for_resource_type(resource_type),
      realm:, client_id: client.client_id, redirect_uri: client.redirect_uris_by_realm.fetch(resource_type).first,
      scope: "openid profile", state: SecureRandom.urlsafe_base64(32), nonce: SecureRandom.urlsafe_base64(32),
      dpop_jkt: "j" * 43, code_challenge: "c" * 43, code_challenge_method: "S256",
      prompt: "omitted", max_age: -1, created_at: now, expires_at: now + 60.seconds,
    )
    request_uri = "#{OidcPushedAuthorizationRequestCoordinator::REQUEST_URI_PREFIX}#{reference}"
    [pending, [["client_id", client.client_id], ["request_uri", request_uri]]]
  end
end
