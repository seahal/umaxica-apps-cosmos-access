# typed: false
# frozen_string_literal: true

module Auth
  module App
    class BaseAppAppleRegistrationAnswersController < ::Auth::App::BaseAppEmailRegistrationAnswersController
      AUTHENTICATION_MODE = :open

      private

      def registration_method = "apple"
    end
  end
end
