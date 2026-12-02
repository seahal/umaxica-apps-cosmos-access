# typed: false
# frozen_string_literal: true

# Visa owns the OpenID Provider and browser-bound authority flows. Each realm
# is constrained to its own Visa host.
scope(module: :visa, as: :visa) do
  {
    app: :service,
    org: :staff,
  }.each do |surface_namespace, realm|
    hosts = Rails.configuration.x.boot_config.fetch(:hosts)
    origin = hosts.public_send("visa_#{realm}")
    public_env = "PUBLIC_VISA_#{realm.to_s.upcase}_URL"
    local_host = "visa.#{surface_namespace}.localhost"

    constraints(host: [origin&.host, ENV[public_env], local_host].compact) do
      scope(module: surface_namespace, as: surface_namespace) do
        resource(
          :ceremony_binding_confirmation,
          only: :show,
          path: "ceremony/:binding_ref/confirmation",
          controller: "/visa/#{surface_namespace}/ceremony_binding_confirmations",
        )

        resource(
          :step_up_completion,
          only: %i(show create),
          path: "verification/completion",
          controller: :step_up_completions,
        )

        namespace(:well_known, path: ".well-known") do
          resource(
            :openid_configuration,
            only: :show, path: "openid-configuration", controller: :discoveries,
            format: false,
          )
          get "oauth-authorization-server", to: "discoveries#oauth_metadata", format: false
          resource(:jwks, only: :show, path: "jwks.json", format: false)
        end

        resource(:health, only: :show, format: false)
        namespace(:health) do
          resource(:liveness, only: :show, format: false)
          resource(:readiness, only: :show, format: false)
          resource(:startup, only: :show, format: false)
        end
        namespace(:api) do
          namespace(:v0) do
            resource(:health, only: :show, path: "health.json", format: false)
            resource(:revision, only: :show, path: "revision.json", format: false)
            resources(:sensitive_admissions, only: :create)
            resource(:sensitive_admission_session, only: :update)
            resource(
              :sensitive_admission_confirmation, only: :create,
                                                 controller: :sensitive_admission_sessions,
            )
          end
        end
        resource(:revision, only: :show, format: false)
        resources(:robots, only: :index, path: "robots.txt")
        resource(:csp_violation_report, only: :create, path: "csp-violation-report")

        namespace(:oauth) do
          namespace :base_sign_in do
            resource :reservation, only: :create
            resource :activation, only: %i(show create)
            resource :cancellation, only: :create
            resource :disposition, only: :create
          end
          if surface_namespace == :app
            get "authorize/bootstrap", to: "authorizations#bootstrap", as: :authorization_bootstrap
          end
          resource(
            :pushed_authorization_request,
            only: :create,
            path: "par",
            controller: "/visa/#{surface_namespace}/oauth/pushed_authorization_requests",
          )
          resource(
            :authorization, only: %i(show create), path: "authorize",
                            controller: "/visa/#{surface_namespace}/oauth/authorizations",
          )
          resource(:token, only: :create, controller: :tokens)
          resource(:introspection, only: :create, path: "introspect", format: false)
          resource(:userinfo, only: %i(show create), controller: :userinfos)
          resource(:revocation, only: :create, path: "revoke", controller: :revocations)
        end

        namespace(:oidc) do
          post "session_status", to: "session_statuses#create", format: false
          resource(:logout, only: %i(show create), controller: :logouts)
          scope(module: :logouts, path: :logout, as: :logout) do
            resource :confirmation, only: :create
            resource :completion, only: :show
          end
          resource(:result, only: :show, controller: "/visa/#{surface_namespace}/oidc/results")
          cancellation_controller = (surface_namespace == :app) ? "oidc/cancellations" : "unavailable_ceremonies"
          resource(:cancellation, only: :show, controller: "/visa/#{surface_namespace}/#{cancellation_controller}")
          if surface_namespace != :org
            resource(:toggle, only: :show)
          end
        end

        namespace :sign do
          namespace :in do
            resource :resolution, only: %i(show create destroy)
            resource :session_delivery, only: %i(show create) if %i(app org).include?(surface_namespace)
            if surface_namespace == :org
              resource :limitation, only: %i(show update destroy),
                                    controller: "/visa/#{surface_namespace}/unavailable_ceremonies"
              post "limitation", to: "/visa/#{surface_namespace}/unavailable_ceremonies#update",
                                 as: :limitation_continue
            end
          end
        end

        namespace :dbsc do
          resource :session, only: :create
        end
      end
    end
  end
end
