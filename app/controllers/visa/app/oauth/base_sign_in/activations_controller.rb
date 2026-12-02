# frozen_string_literal: true

module Visa
  module App
    module Oauth
      module BaseSignIn
        class ActivationsController < ApplicationController
          public

          def show
            render json: reservation_writer.activation_status!(
              reference: reservation_ref, completion: completion_ref, sender_thumbprint: @base_sign_in_sender,
            )
          end

          def create
            render json: reservation_writer.activate!(
              reference: reservation_ref, completion: completion_ref, revision: reservation_revision,
              sender_thumbprint: @base_sign_in_sender,
            )
          end
        end
      end
    end
  end
end
