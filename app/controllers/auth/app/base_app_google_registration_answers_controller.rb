# typed: false
# frozen_string_literal: true

module Auth
  module App
    class BaseAppGoogleRegistrationAnswersController < ::Auth::App::BaseAppEmailRegistrationAnswersController
      AUTHENTICATION_MODE = :open

      private

      def registration_method = "google"
    end
  end
end
