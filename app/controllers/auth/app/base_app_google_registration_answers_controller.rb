# typed: false
# frozen_string_literal: true

module Auth
  module App
    class BaseAppGoogleRegistrationAnswersController < ::Auth::App::BaseAppEmailRegistrationAnswersController
      AUTHENTICATION_MODE = :open

      private

      def registration_method = "google"

      def complete_registration(auth_session, completion)
        auth_session.record_authentication_evidence!(
          method: registration_method,
          subject_ref: completion.fetch("sub"),
          authentication_epoch: completion.fetch("aep"),
        )
        auth_app_sign_oidc_handoff_path
      end
    end
  end
end
