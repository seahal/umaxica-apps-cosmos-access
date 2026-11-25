# frozen_string_literal: true

module Visa
  module Org
    class StepUpCompletionsController < AuthorityController
      include ::BaseStepUpCompletion

      AUTHENTICATION_MODE = :open
      CEREMONY_MODEL = OperatorStepUpCeremonyTransaction
      STEP_UP_BINDING_MODEL = OperatorOidcStepUpBinding
    end
  end
end
