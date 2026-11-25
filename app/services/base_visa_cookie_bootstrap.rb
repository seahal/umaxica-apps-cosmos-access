# typed: false
# frozen_string_literal: true

# The ticket stores only the digest of the nonce that Visa sent to the browser.
class BaseVisaCookieBootstrap
  class Refused < StandardError; end

  Issuance = Data.define(:ticket, :browser_nonce)

  def self.issue!(request_uri:, client_id:, realm:, query_copies: {})
    models = BasePushedAuthorizationConsumer::REALMS.fetch(realm)
    client = OidcClientRegistry.find(client_id)
    raise Refused unless OidcClientRegistry.par_client?(client, resource_type: models.resource_type)

    parent_digest = BasePushedAuthorizationConsumer.reference_digest!(request_uri)
    models.connection.connected_to(role: :writing) do
      under_parent_lock(parent_digest, models:, realm:) do
        pending = models.request.lock.find_by!(reference_digest: parent_digest)
        now = models.request.database_now
        raise Refused unless pending.expires_at > now && pending.client_id == client_id &&
          pending.realm == realm && pending.issuer == OidcIssuer.for_resource_type(models.resource_type)

        BasePushedAuthorizationConsumer.validate_query_copies!(query_copies, pending)
        raise Refused if models.bootstrap_ticket.exists?(parent_digest:)

        ticket = SecureRandom.urlsafe_base64(32)
        browser_nonce = SecureRandom.urlsafe_base64(32)
        models.bootstrap_ticket.create!(
          parent_digest:, ticket_digest: Digest::SHA256.digest(ticket), cookie_digest: Digest::SHA256.digest(browser_nonce),
          issued_at: now, expires_at: pending.expires_at, status: "issued",
        )
        Issuance.new(ticket:, browser_nonce:)
      end
    end
  end

  def self.complete!(ticket:, browser_nonce:, realm:, step_up_session: nil, &)
    models = BasePushedAuthorizationConsumer::REALMS.fetch(realm)
    pattern = BasePushedAuthorizationConsumer::TOKEN
    raise Refused unless pattern.match?(ticket) && pattern.match?(browser_nonce)

    models.connection.connected_to(role: :writing) do
      digest = Digest::SHA256.digest(ticket)
      parent = models.bootstrap_ticket.find_by!(ticket_digest: digest)
      under_parent_lock(parent.parent_digest, models:, realm:) do
        locked = models.bootstrap_ticket.lock.find_by!(ticket_digest: digest)
        consume!(locked, browser_nonce, models:, realm:, step_up_session:, &)
      end
    end
  end

  def self.consume!(ticket, browser_nonce, models:, realm:, step_up_session:, &)
    now = models.bootstrap_ticket.database_now
    raise Refused unless ticket.status == "issued" && ticket.expires_at > now &&
      ActiveSupport::SecurityUtils.secure_compare(ticket.cookie_digest, Digest::SHA256.digest(browser_nonce))

    pending = models.request.lock.find_by!(reference_digest: ticket.parent_digest)
    location = BasePushedAuthorizationConsumer.new(
      client_id: pending.client_id, browser_nonce:, parent_digest: ticket.parent_digest, realm:, step_up_session:,
    ).call(&)
    ticket.update!(status: "spent")
    location
  end

  def self.under_parent_lock(parent_digest, models:, realm:, &)
    SignUpEmailPendingGuard.with_lock(
      namespace: "oidc:par:reference:#{realm}", address_digest: parent_digest.unpack1("H*"),
      model_class: models.request, &
    )
  end
  public_class_method :issue!, :complete!
  private_class_method :under_parent_lock, :consume!
end
