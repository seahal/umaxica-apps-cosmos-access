# frozen_string_literal: true

module Visa
  module App
    class StepUpCompletionsController < AuthorityController
      include ::BaseStepUpCompletion

      AUTHENTICATION_MODE = :open
      CEREMONY_MODEL = ClientStepUpCeremonyTransaction
      STEP_UP_BINDING_MODEL = ClientOidcStepUpBinding
    end
  end
end
