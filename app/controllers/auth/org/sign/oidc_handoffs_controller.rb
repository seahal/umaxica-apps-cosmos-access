# typed: false
# frozen_string_literal: true

module Auth
  module Org
    module Sign
      class OidcHandoffsController < ::Auth::App::Sign::OidcHandoffsController
        AUTHENTICATION_MODE = :open

        private

        def handoff_surface = "org"

        def authentication_subject(auth_session)
          OperatorAuthCeremonyPasskeyEvidence.find_by(operator_auth_ceremony_session_id: auth_session.id)&.subject_ref
        end

        def oidc_method(auth_session)
          "webauthn" if auth_session.authentication_method == "passkey"
        end

        def visa_origin = OidcIssuer.for_resource_type("operator")

        def render_invalid
          render plain: t("sign.org.authentication.operation_unavailable"), status: :bad_request
        end
      end
    end
  end
end
