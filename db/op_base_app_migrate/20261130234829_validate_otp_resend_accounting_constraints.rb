# frozen_string_literal: true

class ValidateOtpResendAccountingConstraints < ActiveRecord::Migration[8.2]
  disable_ddl_transaction!

  CONSTRAINTS = [
    [:client_email_ceremony_transactions, "client_email_otp_resend_count_bounds"],
    [:client_telephone_ceremony_transactions, "client_telephone_otp_resend_count_bounds"],
    [:client_step_up_ceremony_transactions, "client_step_up_otp_resend_count_bounds"],
  ].freeze

  def change
    CONSTRAINTS.each do |table, name|
      validate_check_constraint(table, name:)
    end
  end
end
