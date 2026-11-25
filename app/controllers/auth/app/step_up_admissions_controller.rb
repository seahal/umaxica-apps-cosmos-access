# frozen_string_literal: true

module Auth
  module App
    class StepUpAdmissionsController < BaseFapiAdmissionsController
      private

      def step_up_admission? = true

      def admission_step_up_path = auth_app_verification_path
    end
  end
end
