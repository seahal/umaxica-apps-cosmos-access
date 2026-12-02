# frozen_string_literal: true

# Run with Bundler from either participating checkout. This harness does not load
# the Auth-only browser HTTP guard or its Governance fake.
require "socket"
require "fileutils"
require "ipaddr"

email_run = ENV.fetch("REGISTRATION_E2E_METHOD") == "email"
rails_mode = email_run ? "development" : "test"
abort "Registration E2E requires its dedicated Rails mode" unless
  ENV.fetch("RAILS_ENV") == rails_mode && ENV.fetch("RACK_ENV") == rails_mode &&
    (email_run ? !ENV.key?("RAILS_BROWSER_E2E") : ENV.fetch("RAILS_BROWSER_E2E") == "1") &&
    !ENV.key?("RAILS_MASTER_KEY")
abort "Registration E2E requires the dedicated loopback proxy" unless
  ENV.fetch("https_proxy") == "http://127.0.0.1:3293" && ENV.fetch("http_proxy") == ENV.fetch("https_proxy")
abort "Registration E2E requires a dedicated Valkey namespace" unless
  ENV.fetch("VALKEY_NAMESPACE_RUN_ID").start_with?("registration-e2e-")

port = { "access" => 3290, "cockpit" => 3291 }.fetch(ARGV.fetch(0))
key_directory = File.realpath(ARGV.fetch(1))
abort "Registration E2E requires a private temporary key directory" unless
  key_directory.start_with?("/tmp/registration-e2e.") && File.stat(key_directory).mode.nobits?(0o077)
if ARGV.first == "access"
  ENV["OIDC_CLIENT_BASE_RP_APP_WW_PUBLIC_KEYSET"] = File.read(File.join(key_directory, "cockpit-public.jwks"))
end
loopback_address = IPAddr.new(Socket::INADDR_LOOPBACK, Socket::AF_INET).to_s
listener = TCPServer.new(loopback_address, port)
listener.close_on_exec = true
require File.expand_path("config/boot")
require File.expand_path("config/application")
require "puma"

FileUtils.mkdir_p(Rails.root.join("tmp"))
lock = Rails.root.join("tmp/parallel-test-databases.lock").open(File::RDWR | File::CREAT, 0o600)
abort "Test databases are in use by another test process" unless lock.flock(File::LOCK_EX | File::LOCK_NB)

if email_run
  # The real H1 loader requires development. Only this launcher maps the
  # development connection slot to the verified test database configuration.
  require_relative "database"
  RegistrationE2eDatabase.bind_development_to_test!
  configuration = Rails.application.config
  configuration.enable_reloading = false
  configuration.action_mailer.delivery_method = :test
  configuration.active_job.queue_adapter = :test
  Rails.application.config.after_initialize do
    Rails.application.config.action_mailer.delivery_method = :test
    Rails.application.config.active_job.queue_adapter = :test
    ActionMailer::Base.delivery_method = :test
    ActiveJob::Base.queue_adapter = :test
  end
end
Rails.application.initialize!
if email_run
  effective = ActiveRecord::Base.configurations.configs_for(env_name: rails_mode, include_hidden: true)
  Umaxica::TestEnvironment::DatabaseSafety.verify_catalog!(configurations: effective, rails_environment: "test")
else
  Umaxica::TestEnvironment::DatabaseSafety.verify_catalog!
end
abort "Registration E2E requires CSRF protection and a local test delivery adapter" unless
  ActionController::Base.allow_forgery_protection &&
    Rails.configuration.action_mailer.delivery_method == :test &&
    Rails.configuration.sms_provider == "test" &&
    Rails.configuration.active_job.queue_adapter == :test

if ARGV.first == "access"
  require File.expand_path("test/support/turnstile_verifier_stub")
  Rails.application.config.x.turnstile.verifier = "TurnstileVerifierStub"
  TurnstileVerifierStub.challenge_enabled = true
  TurnstileVerifierStub.challenge_response = { "success" => true }
  TurnstileVerifierStub.response = { "success" => true }
end

adapter = Flipper::Adapters::Memory.new
Flipper.configure { |config| config.adapter { adapter } }
flipper = Flipper.new(adapter)
slots = (ARGV.first == "access") ? %i(auth_service visa_service) : %i(base_service)
slots.each { |slot| flipper.enable(FqdnAvailabilityRegistry.flag_name_for(slot)) }
%i(sign_in_available_app sign_up_available_app app_registration_available).each { |flag| flipper.enable(flag) }

server = Puma::Server.new(Rails.application)
server.binder.inherit_tcp_listener(loopback_address, port, listener)
%w(INT TERM).each { |signal| Signal.trap(signal) { server.stop } }
thread = server.run
puts "Registration Rails listener ready on #{port}"
STDOUT.flush
thread.join
