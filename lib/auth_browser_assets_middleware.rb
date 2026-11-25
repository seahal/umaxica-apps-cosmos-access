# frozen_string_literal: true

# Serve only the public modules that Auth's same-origin CSP permits.
class AuthBrowserAssetsMiddleware
  MODULE_PATH = %r{\Aauth/(?:history_guard|webauthn/(?:entry|binding|ceremony|transport|codec))-[0-9a-f]{8}\.js\z}

  def initialize(app, assembly:, hosts:)
    @app = app
    @assembly = assembly
    @hosts = hosts.auth_origins.map(&:host).freeze
    @server = Propshaft::Server.new(app, assembly)
  end

  public

  def call(env)
    path = env.fetch("PATH_INFO")
    return @app.call(env) unless path.start_with?(@assembly.prefix)
    return @app.call(env) unless MODULE_PATH.match?(path.delete_prefix(@assembly.prefix))
    return @app.call(env) unless @hosts.include?(ActionDispatch::Request.new(env).host)

    @server.call(env)
  end
end
