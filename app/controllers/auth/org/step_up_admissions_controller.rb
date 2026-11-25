# frozen_string_literal: true

module Auth
  module Org
    class StepUpAdmissionsController < BaseFapiAdmissionsController
      private

      def step_up_admission? = true

      def admission_step_up_path = auth_org_verification_path
    end
  end
end
