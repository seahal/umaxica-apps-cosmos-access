# frozen_string_literal: true

module Visa
  module Org
    module Oauth
      module BaseSignIn
        class ReservationsController < ApplicationController
          public

          def create
            render json: reservation_writer.redeem!(
              code: params.expect(:code), redirect_uri: params.expect(:redirect_uri),
              code_verifier: params.expect(:code_verifier), sender_thumbprint: @base_sign_in_sender,
            )
          end
        end
      end
    end
  end
end
