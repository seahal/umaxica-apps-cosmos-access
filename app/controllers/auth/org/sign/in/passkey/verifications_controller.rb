# frozen_string_literal: true

module Auth
  module Org
    module Sign
      module In
        module Passkey
          class VerificationsController < Auth::App::Sign::In::Passkey::VerificationsController
            AUTHENTICATION_MODE = :open
          end
        end
      end
    end
  end
end
