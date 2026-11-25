# frozen_string_literal: true

require_relative "config_values_origin_value"
require_relative "config_values_host_family_values"
require_relative "config_values_jump_gateway_values"
require_relative "jit_utils_email_validator"

module AppConfigLoader
  module_function

  def load!(env: ENV, rails_env: Rails.env)
    production = rails_env.production?
    hosts = ConfigValues::HostFamilyValues.build(env: env, production: production)
    jump = ConfigValues::JumpGatewayValues.build(env: env)
    validate_otp_sender_addresses!(env)

    {
      hosts: hosts,
      jump: jump,
    }.freeze
  end

  def validate_otp_sender_addresses!(env)
    %w(SMTP_FROM_ADDRESS_APP_OTP SMTP_FROM_ADDRESS_ORG_OTP).each do |name|
      unless JitUtilsEmailValidator.valid?(env.fetch(name))
        raise ArgumentError, "#{name} must be an email address"
      end
    end
  end
  private_class_method :validate_otp_sender_addresses!
end
