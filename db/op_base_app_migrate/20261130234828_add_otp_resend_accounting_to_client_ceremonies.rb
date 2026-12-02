# frozen_string_literal: true

class AddOtpResendAccountingToClientCeremonies < ActiveRecord::Migration[8.2]
  OTP_FIELDS = %w(otp_resend_count otp_issued_at).freeze
  EMAIL_FIELDS = %w(
    purpose otp_generation otp_verifier otp_expires_at otp_consumed_at otp_cancelled_at
    otp_receipt_verifier otp_result_expires_at surface transaction_id actor_ref session_ref
    operation expires_at email_candidate_ref normalized_email_digest bootstrap_ceremony_transaction_ref
  ).freeze
  TELEPHONE_FIELDS = %w(
    purpose otp_generation otp_verifier otp_expires_at otp_consumed_at otp_cancelled_at
    otp_receipt_verifier otp_result_expires_at surface transaction_id actor_ref session_ref
    operation expires_at telephone_candidate_ref normalized_number_digest
  ).freeze

  def up
    add_resend_columns(:client_email_ceremony_transactions, issue_time: true)
    add_resend_columns(:client_telephone_ceremony_transactions, issue_time: true)
    add_resend_columns(:client_step_up_ceremony_transactions, issue_time: false)
    replace_terminal_otp_trigger(:email, EMAIL_FIELDS + OTP_FIELDS)
    replace_terminal_otp_trigger(:telephone, TELEPHONE_FIELDS + OTP_FIELDS)
  end

  def down
    replace_terminal_otp_trigger(:email, EMAIL_FIELDS)
    replace_terminal_otp_trigger(:telephone, TELEPHONE_FIELDS)
    remove_check_constraint(:client_email_ceremony_transactions, name: "client_email_otp_resend_count_bounds")
    remove_check_constraint(:client_telephone_ceremony_transactions, name: "client_telephone_otp_resend_count_bounds")
    remove_check_constraint(:client_step_up_ceremony_transactions, name: "client_step_up_otp_resend_count_bounds")
    remove_column(:client_email_ceremony_transactions, :otp_issued_at)
    remove_column(:client_telephone_ceremony_transactions, :otp_issued_at)
    remove_column(:client_email_ceremony_transactions, :otp_resend_count)
    remove_column(:client_telephone_ceremony_transactions, :otp_resend_count)
    remove_column(:client_step_up_ceremony_transactions, :otp_resend_count)
  end

  private

  def add_resend_columns(table, issue_time:)
    add_column(table, :otp_resend_count, :integer, default: 3, null: false)
    change_column_default(table, :otp_resend_count, from: 3, to: 0)
    name = "#{table.to_s.delete_suffix("_ceremony_transactions")}_otp_resend_count_bounds"
    add_check_constraint(table, "otp_resend_count BETWEEN 0 AND 3", name:, validate: false)
    add_column(table, :otp_issued_at, :timestamptz) if issue_time
  end

  def replace_terminal_otp_trigger(channel, protected_fields)
    new_fields = protected_fields.map { |field| "NEW.#{field}" }.join(", ")
    old_fields = protected_fields.map { |field| "OLD.#{field}" }.join(", ")

    safety_assured do
      execute(<<~SQL.squish)
        CREATE OR REPLACE FUNCTION enforce_client_#{channel}_terminal_otp_facts() RETURNS trigger
        LANGUAGE plpgsql AS $$
        BEGIN
          IF (OLD.otp_consumed_at IS NOT NULL OR OLD.otp_cancelled_at IS NOT NULL)
             AND ROW(#{new_fields}) IS DISTINCT FROM ROW(#{old_fields}) THEN
            RAISE EXCEPTION 'terminal OTP facts are immutable';
          END IF;
          RETURN NEW;
        END;
        $$;
      SQL
    end
  end
end
