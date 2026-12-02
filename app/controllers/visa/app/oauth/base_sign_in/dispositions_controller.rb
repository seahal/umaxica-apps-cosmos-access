# frozen_string_literal: true

module Visa
  module App
    module Oauth
      module BaseSignIn
        class DispositionsController < ApplicationController
          public

          def create
            render json: reservation_writer.disposition!(
              reference: reservation_ref, completion: completion_ref, base_outcome: params.expect(:base_outcome),
              receipt: params.expect(:receipt), sender_thumbprint: @base_sign_in_sender,
            )
          end
        end
      end
    end
  end
end
