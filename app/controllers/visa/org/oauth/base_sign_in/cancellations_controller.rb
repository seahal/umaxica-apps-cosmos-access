# frozen_string_literal: true

module Visa
  module Org
    module Oauth
      module BaseSignIn
        class CancellationsController < ApplicationController
          public

          def create
            render json: reservation_writer.cancel!(
              reference: reservation_ref, revision: reservation_revision, sender_thumbprint: @base_sign_in_sender,
            )
          end
        end
      end
    end
  end
end
