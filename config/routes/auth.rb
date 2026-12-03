# typed: false
# frozen_string_literal: true

# Auth owns app and org credential gateway surfaces. Visa owns the OpenID
# Provider and Authorization Server endpoints.
scope(module: :auth, as: :auth) do
  # User credential gateway host. Hosts listed declaratively (DRY intentionally broken).
  constraints(
    host: [Rails.configuration.x.boot_config.fetch(:hosts).auth_service.host, ENV["PUBLIC_AUTH_SERVICE_URL"],
           "auth.app.localhost",].compact,
  ) do
    scope(module: :app, as: :app) do
      namespace(:well_known, path: ".well-known") do
        resource(:jwks, only: :show, path: "jwks.json", format: false)
      end

      # Deployment identifier endpoint.
      resource(:revision, only: :show, format: false)

      resource(:health, only: :show, format: false)
      namespace(:health) do
        resource(:liveness, only: :show, format: false)
        resource(:readiness, only: :show, format: false)
        resource(:startup, only: :show, format: false)
      end

      # Machine-readable health and revision. The literal ".json" is part of the path, not a Rails
      # format token (`format: false`), mirroring the `.well-known/jwks.json` precedent above.
      # These are JSON-only; the controllers answer 406 to any other `Accept`.
      namespace(:api) do
        namespace(:v0) do
          resource(:health, only: :show, path: "health.json", format: false)
          resource(:revision, only: :show, path: "revision.json", format: false)
        end
      end

      resources(:robots, only: :index, path: "robots.txt")
      resource(:sitemap, only: :show, path: "sitemap.xml")
      resource(:csp_violation_report, only: :create, path: "csp-violation-report")
      get("service-worker", to: "service_worker_retirements#show", as: :pwa_service_worker)
      resource(
        :ceremony,
        only: :show,
        controller: "/auth/app/base_fapi_admissions",
      )

      namespace :apple do
        resources :notifications, only: :create
      end

      # Canonical ceremony entrypoints and authed-out confirmation/cleanup.
      namespace :sign do
        resource :registration, only: :show, path: "up", controller: :ups, as: :up
        resource :session, only: :show, path: "in", controller: :ins, as: :in
        resource :oidc_handoff, only: :show, path: "oidc/handoff", controller: "/auth/app/sign/oidc_handoffs"
        # First-page cancellation and sign-in/sign-up switching.
        resource :cancellation, only: :create
        resource :toggle, only: :create
      end

      # Sign-up and sign-in ceremonies.
      namespace :sign do
        # Auth-up ceremony.
        namespace(:up) do
          resource(:email, only: %i(new create), controller: "/auth/app/base_app_email_registrations")
          resource(:telephone, only: %i(new create), controller: "/auth/app/base_app_telephone_registrations")

          namespace(:guard) do
            resource(:apple, only: :show, controller: "/auth/app/base_app_apple_registration_answers")
            resource(:google, only: :show, controller: "/auth/app/base_app_google_registration_answers")
            resource(:email, only: :show, controller: "/auth/app/base_app_email_registration_answers")
          end

          namespace(:requirements) do
            namespace(:apple) do
              resource(
                :confirmation, only: %i(show update),
                               controller: "/auth/app/base_app_google_registration_steps",
                               defaults: { google_stage: :confirmation, registration_provider: "apple" },
              )
              resource(
                :confirmation, only: :destroy, controller: "/auth/app/sign/cancellations",
                               defaults: { flow_method: "apple", flow_phase: "social_callback" },
              )
              resource(
                :birthdate, only: %i(show update),
                            controller: "/auth/app/base_app_google_registration_steps",
                            defaults: { google_stage: :birthdate, registration_provider: "apple" },
              )
              resource(
                :birthdate, only: :destroy, controller: "/auth/app/sign/cancellations",
                            defaults: { flow_method: "apple", flow_phase: "contact_verified" },
              )
            end

            namespace(:google) do
              resource(
                :confirmation, only: %i(show update),
                               controller: "/auth/app/base_app_google_registration_steps",
                               defaults: { google_stage: :confirmation },
              )
              resource(
                :confirmation, only: :destroy, controller: "/auth/app/sign/cancellations",
                               defaults: { flow_method: "google", flow_phase: "social_callback" },
              )
              resource(
                :birthdate, only: %i(show update),
                            controller: "/auth/app/base_app_google_registration_steps",
                            defaults: { google_stage: :birthdate },
              )
              resource(
                :birthdate, only: :destroy, controller: "/auth/app/sign/cancellations",
                            defaults: { flow_method: "google", flow_phase: "contact_verified" },
              )
            end

            namespace(:email) do
              resource(:otp, only: %i(show create update), controller: "/auth/app/base_app_email_registrations")
              resource(
                :otp, only: :destroy, controller: "/auth/app/sign/cancellations",
                      defaults: { flow_method: "email", flow_phase: "contact" },
              )
              resource(:birthdate, only: %i(show update), controller: "/auth/app/base_app_email_registration_passkeys")
              resource(
                :birthdate, only: :destroy, controller: "/auth/app/sign/cancellations",
                            defaults: { flow_method: "email", flow_phase: "contact_verified" },
              )
            end

            namespace(:telephone) do
              resource(:otp, only: %i(show create update), controller: "/auth/app/base_app_telephone_registrations")
              resource(
                :otp, only: :destroy, controller: "/auth/app/sign/cancellations",
                      defaults: { flow_method: "telephone", flow_phase: "contact" },
              )
              resource(
                :passkey, only: %i(show create
                                   update), controller: "/auth/app/base_app_telephone_registration_passkeys",
              )
              resource(
                :passkey, only: :destroy, controller: "/auth/app/sign/cancellations",
                          defaults: { flow_method: "telephone", flow_phase: "guardrail" },
              )
              resource(:secret, only: %i(show create update destroy), controller: "/auth/app/unavailable_ceremonies") do
                post :reattempt
              end
              resource(
                :birthdate, only: %i(show update), controller: "/auth/app/base_app_telephone_registration_birthdates",
              )
              resource(
                :birthdate, only: :destroy, controller: "/auth/app/sign/cancellations",
                            defaults: { flow_method: "telephone", flow_phase: "contact_verified" },
              )
            end
          end
        end

        # Sign-in ceremony.
        namespace :in do
          resource :email, only: %i(new create edit update destroy), controller: "/auth/app/base_app_email_sign_ins"

          resource :passkey, only: :new
          resource :secret, only: %i(new create)
          namespace :passkey do
            resource :options, only: :create
            resource :verification, only: :create
          end

          resource :requirements, only: :show, controller: "/auth/app/unavailable_ceremonies"

          # `destroy` cancels the pending second-factor ceremony.
          resource :challenge, only: %i(show destroy), controller: "/auth/app/unavailable_ceremonies"
          namespace :challenge do
            resource :passkey, only: %i(new create), controller: "/auth/app/unavailable_ceremonies"
          end
        end
      end

      namespace(:social) do
        resource :link_start, only: %i(show create)
        resource :link_handoff, only: %i(show create)
        resource :google, only: :create, controller: "/auth/app/unavailable_ceremonies"
        resource :apple, only: :create, controller: "/auth/app/unavailable_ceremonies"
        resource :link_completion, only: :create, controller: "/auth/app/unavailable_ceremonies"
        # Existing provider callback paths refuse ceremonies without Governance.
        get(
          "google/callback",
          to: "/auth/app/base_app_google_callbacks#show",
          as: :google_callback,
          defaults: { provider: "google" },
        )

        get(
          "apple/callback",
          to: "/auth/app/base_app_google_callbacks#show",
          as: :apple_callback,
          defaults: { provider: "apple" },
        )

        # Existing provider entry paths refuse ceremonies without Governance.
        scope :google, as: :google, defaults: { provider: "google", intent: "login" } do
          resource :session, only: :create, controller: "/auth/app/unavailable_ceremonies"
          resource :registration, only: :create, controller: "/auth/app/unavailable_ceremonies",
                                  defaults: { entry: "auth_up" }
        end

        scope :apple, as: :apple, defaults: { provider: "apple", intent: "login" } do
          resource :session, only: :create, controller: "/auth/app/unavailable_ceremonies"
          resource :registration, only: :create, controller: "/auth/app/unavailable_ceremonies",
                                  defaults: { entry: "auth_up" }
        end
      end

      # Step-up verification.
      resource :verification, only: :show, controller: "/auth/app/step_up_passkeys"
      namespace :verification do
        post :cancellation, to: "/auth/app/step_up_passkeys#cancel"
      end
      namespace :verification do
        resource :setup, only: :new, controller: "/auth/app/unavailable_ceremonies"
        resource :handoff, only: :show, controller: "/auth/app/step_up_admissions"
        post "passkey/options", to: "/auth/app/step_up_passkeys#options", as: :passkey_options
        resource :passkey, only: :create, controller: "/auth/app/step_up_passkeys"
        get :totp, to: "/auth/app/step_up_passkeys#totp"
        post :totp, to: "/auth/app/step_up_passkeys#verify_totp"
        get :email, to: "/auth/app/step_up_passkeys#email"
        post "email/delivery", to: "/auth/app/step_up_passkeys#send_email_code"
        post :email, to: "/auth/app/step_up_passkeys#verify_email_code"

        namespace :registration do
          resource :email, only: %i(new create edit update)
          post "email/redelivery", to: "/auth/app/verification/registration/emails#redeliver", as: :email_redelivery
          post "email/cancellation", to: "/auth/app/verification/registration/emails#cancel", as: :email_cancellation
          resource :telephone, only: %i(new create edit update)
          post "telephone/redelivery", to: "/auth/app/verification/registration/telephones#redeliver",
                                       as: :telephone_redelivery
          post "telephone/cancellation", to: "/auth/app/verification/registration/telephones#cancel",
                                         as: :telephone_cancellation
          resource :totp, only: %i(new create show update)
          post "totp/cancellation", to: "/auth/app/verification/registration/totps#cancel", as: :totp_cancellation
          post "passkey/options", to: "/auth/app/settings_passkeys#options", as: :passkey_options
          resource :passkey, only: %i(new create), controller: "/auth/app/settings_passkeys"
          post "passkey/cancellation", to: "/auth/app/settings_passkeys#cancel", as: :passkey_cancellation
          resource :handoff, only: %i(show create), controller: "/auth/app/unavailable_ceremonies"
        end

        resources :emails, only: %i(new create edit update), controller: "/auth/app/unavailable_ceremonies" do
          resource :redelivery, only: :create, controller: "/auth/app/unavailable_ceremonies"
        end
      end

      # Credential setup is unavailable until the Governance credential API is implemented.
      namespace :settings do
        namespace :totps do
          resource :enrollment, only: %i(create destroy), controller: "/auth/app/unavailable_ceremonies"
          resource :handoff, only: %i(show create), controller: "/auth/app/unavailable_ceremonies"
        end
        resources :totps, only: %i(new create), controller: "/auth/app/unavailable_ceremonies"
        resource :apple, only: %i(show edit create destroy), controller: "/auth/app/unavailable_ceremonies"
        resource :google, only: %i(show edit create destroy), controller: "/auth/app/unavailable_ceremonies"
      end
    end
  end

  # Staff credential gateway host.
  constraints(
    host: [Rails.configuration.x.boot_config.fetch(:hosts).auth_staff.host, ENV["PUBLIC_AUTH_STAFF_URL"],
           "auth.org.localhost",].compact,
  ) do
    scope(module: :org, as: :org) do
      namespace(:well_known, path: ".well-known") do
        resource(:jwks, only: :show, path: "jwks.json", format: false)
      end

      # Deployment identifier endpoint.
      resource(:revision, only: :show, format: false)

      resource(:health, only: :show, format: false)
      namespace(:health) do
        resource(:liveness, only: :show, format: false)
        resource(:readiness, only: :show, format: false)
        resource(:startup, only: :show, format: false)
      end

      # Machine-readable health and revision. The literal ".json" is part of the path, not a Rails
      # format token (`format: false`), mirroring the `.well-known/jwks.json` precedent above.
      # These are JSON-only; the controllers answer 406 to any other `Accept`.
      namespace(:api) do
        namespace(:v0) do
          resource(:health, only: :show, path: "health.json", format: false)
          resource(:revision, only: :show, path: "revision.json", format: false)
        end
      end

      resources(:robots, only: :index, path: "robots.txt")
      resource(:sitemap, only: :show, path: "sitemap.xml")
      resource(:csp_violation_report, only: :create, path: "csp-violation-report")
      get("service-worker", to: "service_worker_retirements#show", as: :pwa_service_worker)
      resource(
        :ceremony,
        only: :show,
        controller: "/auth/org/base_fapi_admissions",
      )

      # Staff management areas.

      # Canonical ceremony entrypoints and authed-out confirmation.
      namespace :sign do
        resource :registration, only: :show, path: "up", controller: "/auth/org/unavailable_ceremonies", as: :up
        resource :session, only: :show, path: "in", controller: "/auth/org/sign/in/passkeys", as: :in
        resource :oidc_handoff, only: :show, path: "oidc/handoff", controller: "/auth/org/sign/oidc_handoffs"
        # First-page cancellation. Org has no public sign-up, so it has no switch action.
        resource :cancellation, only: :create, controller: "/auth/org/unavailable_ceremonies"
        namespace :up do
          resource :ingress, only: :show, controller: "/auth/org/unavailable_ceremonies"
        end
      end

      # Sign-up and sign-in ceremonies.
      namespace :sign do
        # Sign-in ceremony.
        namespace :in do
          resource :passkey, only: :new, controller: "/auth/org/sign/in/passkeys"

          namespace :passkey do
            resource :options, only: :create, controller: "/auth/org/sign/in/passkey/options"
            resource :verification, only: :create, controller: "/auth/org/sign/in/passkey/verifications"
          end

          # Emergency Access (Restricted Mode). Org only, Passkey only, and no
          # Entra stage: it is the way in when the Entra path is unavailable.
          # The ceremony is the same shape as the normal passkey ceremony above
          # because it is the same implementation with a different ceremony
          # purpose and post-verification context; only the entry differs.
          # There is deliberately no emergency sign-up and no emergency
          # sign-out -- both modes terminate through Visa's OIDC logout surface.
          # See docs/security/org-emergency-access.md.
          namespace :emergency do
            resource :passkey, only: :new, controller: "/auth/org/unavailable_ceremonies"

            namespace :passkey do
              resource :options, only: :create, controller: "/auth/org/unavailable_ceremonies"
              resource :verification, only: :create, controller: "/auth/org/unavailable_ceremonies"
            end
          end

          resource :requirements, only: :show, controller: "/auth/org/unavailable_ceremonies"
          # No second-factor challenge: every org sign-in completes as a passkey sign-in, which
          # bypasses MFA, so no org state reaches MFA_PENDING.
        end
      end

      # OmniAuth-based Entra ID (Microsoft) sign-in.
      # See adr/org-entra-omniauth-strategy-migration.md.
      namespace(:social) do
        resource :entra, only: :create, controller: "/auth/org/unavailable_ceremonies"
        scope :entra, as: :entra, defaults: { provider: "entra" } do
          resource :session, only: %i(new create), controller: "/auth/org/unavailable_ceremonies"
        end

        # Existing Entra callback paths refuse ceremonies without Governance.
        get(
          "entra/callback",
          to: "/auth/org/unavailable_ceremonies#show",
          as: :entra_callback,
          defaults: { provider: "entra" },
        )

        get(
          "entra/failure",
          to: "/auth/org/unavailable_ceremonies#show",
          as: :entra_failure,
        )
      end

      # Step-up verification.
      resource :verification, only: :show, controller: "/auth/org/step_up_passkeys"
      namespace :verification do
        post :cancellation, to: "/auth/org/step_up_passkeys#cancel"
      end
      namespace :verification do
        resource :setup, only: :new, controller: "/auth/org/unavailable_ceremonies"
        resource :handoff, only: :show, controller: "/auth/org/step_up_admissions"
        post "passkey/options", to: "/auth/org/step_up_passkeys#options", as: :passkey_options
        resource :passkey, only: :create, controller: "/auth/org/step_up_passkeys"

        namespace :registration do
          post "passkey/options", to: "/auth/org/unavailable_ceremonies#create", as: :passkey_options
          resource :passkey, only: %i(new create), controller: "/auth/org/unavailable_ceremonies"
          resource :handoff, only: %i(show create), controller: "/auth/org/unavailable_ceremonies"
        end
      end
    end
  end
end
