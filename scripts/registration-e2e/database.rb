# frozen_string_literal: true

module RegistrationE2eDatabase
  def self.bind_development_to_test!
    configuration = Rails.application.config
    require "umaxica/test_environment/database_safety"
    safety = Umaxica::TestEnvironment::DatabaseSafety
    test_config = configuration.database_configuration.fetch("test")
    test_connections = ActiveRecord::DatabaseConfigurations.new({ "test" => test_config })
      .configs_for(env_name: "test", include_hidden: true)
    safety.verify_catalog!(configurations: test_connections, rails_environment: "test")
    configuration.define_singleton_method(:database_configuration) {
      { "development" => test_config, "test" => test_config }
    }
  end
end
