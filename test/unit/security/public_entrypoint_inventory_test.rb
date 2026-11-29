# typed: false
# frozen_string_literal: true

require "test_helper"

module Security
  class PublicEntrypointInventoryTest < ActiveSupport::TestCase
    self.fixture_table_names = []

    APP_CONTROLLER_PREFIXES = %w(auth visa).freeze

    APPLICATION_CLASS_PREFIXES = %w(Auth:: Visa::).freeze

    PUBLIC_MODES = %i(bare open guest).freeze
    PRIVATE_MODES = %i(private deny_all).freeze

    DOCUMENT_PATH = Rails.root.join("docs/security/public-entrypoints.md")
    DOCUMENTED_CATEGORY_IDS = %w(
      PUBLIC_LOCAL_AUTH_ADMISSION
      PUBLIC_HEALTH
      PUBLIC_REVISION
      PUBLIC_CSP_REPORTS
      PUBLIC_WELL_KNOWN
      PUBLIC_ROBOTS_SITEMAPS
      PUBLIC_DBSC
      PUBLIC_OAUTH_OIDC_SSO
      PUBLIC_SIGN_IN_UP
      PUBLIC_AUTH_STEP_UP
      PUBLIC_SOCIAL
      PUBLIC_APPLE_NOTIFICATIONS
    ).freeze

    RouteEntry = Struct.new(:verb, :path, :controller_path, :action, :controller_class, :mode, keyword_init: true)

    test "public entrypoint documentation names every enforced category" do
      content = File.read(DOCUMENT_PATH)

      DOCUMENTED_CATEGORY_IDS.each do |category_id|
        assert_includes content, "`#{category_id}`"
      end
    end

    test "first credential registration is limited to the two Auth APP resource contracts" do
      {
        "auth/app/verification/registration/emails" => Auth::App::Verification::Registration::EmailsController,
        "auth/app/verification/registration/totps" => Auth::App::Verification::Registration::TotpsController,
      }.each do |controller_path, controller_class|
        routes = Rails.application.routes.routes.select { |route| route.defaults[:controller] == controller_path }

        assert_equal 5, routes.size
        assert_equal :excluded, controller_class.sign_entry_classification_value
        assert_equal "auth-app", RuntimeRole.route_owner(controller_path)
        routes.each do |route|
          action = route.defaults.fetch(:action)
          entry = RouteEntry.new(
            verb: route.verb, path: route.path.spec.to_s.sub(/\(\.:format\)\z/, ""),
            controller_path:, action:, mode: authentication_mode(controller_class, action),
          )

          assert documented_public_category(entry), "#{entry.verb} #{entry.path} #{entry.action}"
        end
      end
    end

    test "Visa DBSC registration is public only through the realm-local protocol route" do
      {
        "visa/app/dbsc/sessions" => Visa::App::Dbsc::SessionsController,
        "visa/org/dbsc/sessions" => Visa::Org::Dbsc::SessionsController,
      }.each do |controller_path, controller_class|
        routes = Rails.application.routes.routes.select { |route| route.defaults[:controller] == controller_path }

        assert_equal 1, routes.size
        route = routes.first
        action = route.defaults.fetch(:action)
        entry = RouteEntry.new(
          verb: route.verb, path: route.path.spec.to_s.sub(/\(\.:format\)\z/, ""),
          controller_path:, action:, mode: authentication_mode(controller_class, action),
        )

        assert documented_public_category(entry)
      end
    end

    test "application routes resolve to locally declared authentication modes" do
      missing =
        application_route_entries.filter_map do |entry|
          next if local_authentication_declaration?(entry.controller_class)

          "#{entry.verb} #{entry.path} => #{entry.controller_path}##{entry.action}"
        end

      assert_empty missing, "Application routes must declare authentication mode locally:\n#{missing.join("\n")}"
    end

    test "public application routes are covered by the documented public categories" do
      undocumented =
        application_route_entries.filter_map do |entry|
          next unless PUBLIC_MODES.include?(entry.mode)
          next if documented_public_category(entry)

          "#{entry.mode} #{entry.verb} #{entry.path} => #{entry.controller_path}##{entry.action}"
        end

      assert_empty undocumented, "Public routes need a documented category:\n#{undocumented.join("\n")}"
    end

    test "private and deny-all routes are not public entrypoints" do
      wrongly_public =
        application_route_entries.filter_map do |entry|
          next unless PRIVATE_MODES.include?(entry.mode)
          next unless documented_public_category(entry)

          "#{entry.mode} #{entry.verb} #{entry.path} => #{entry.controller_path}##{entry.action}"
        end

      assert_empty wrongly_public, "Private routes must not match public categories:\n#{wrongly_public.join("\n")}"
    end

    test "Auth admission attachment is GET-only on the account surfaces" do
      entries =
        application_route_entries.select do |entry|
          entry.controller_path.match?(%r{\Aauth/(app|org)/unavailable_ceremonies\z}) &&
            entry.path == "/ceremony"
        end

      assert_equal 2, entries.size
      assert_equal ["GET"], entries.map(&:verb).uniq
      assert_equal ["show"], entries.map(&:action).uniq
      assert_equal ["/ceremony"], entries.map(&:path).uniq
    end

    private

    def application_route_entries
      Rails.application.routes.routes.filter_map do |route|
        controller_path = route.defaults[:controller].to_s
        action = route.defaults[:action].to_s
        next if controller_path.blank? || action.blank?
        next unless application_controller_path?(controller_path)

        controller_class = "#{controller_path.camelize}Controller".safe_constantize
        mode = authentication_mode(controller_class, action)

        RouteEntry.new(
          verb: route.verb.presence || "ANY",
          path: route.path.spec.to_s.sub(/\(\.:format\)\z/, ""),
          controller_path: controller_path,
          action: action,
          controller_class: controller_class,
          mode: mode,
        )
      end
    end

    def application_controller_path?(controller_path)
      APP_CONTROLLER_PREFIXES.any? { |prefix| controller_path.start_with?("#{prefix}/") }
    end

    def authentication_mode(controller_class, action)
      flunk("Missing controller class for application route") if controller_class.blank?
      flunk("Unexpected controller class #{controller_class.name}") unless
        application_controller_class?(controller_class)

      if controller_class.respond_to?(:authentication_mode_for)
        controller_class.authentication_mode_for(action)
      elsif controller_class.const_defined?(:AUTHENTICATION_MODE, false)
        controller_class.const_get(:AUTHENTICATION_MODE, false)
      else
        flunk("#{controller_class.name} does not expose authentication mode metadata")
      end
    end

    def application_controller_class?(controller_class)
      controller_class.name.start_with?(*APPLICATION_CLASS_PREFIXES)
    end

    def local_authentication_declaration?(controller_class)
      controller_class.const_defined?(:AUTHENTICATION_MODE, false) ||
        (controller_class.respond_to?(:local_authentication_mode_rules) &&
          controller_class.local_authentication_mode_rules.present?)
    end

    def documented_public_category(entry)
      return false unless PUBLIC_MODES.include?(entry.mode)

      documented_public_content?(entry) || documented_public_auth?(entry) || documented_public_api?(entry)
    end

    def documented_public_content?(entry)
      public_local_auth_admission?(entry) ||
        public_health?(entry) ||
        public_revision?(entry) ||
        public_csp_report?(entry) ||
        public_well_known?(entry) ||
        public_robots_or_sitemap?(entry) ||
        public_dbsc?(entry)
    end

    def documented_public_auth?(entry)
      public_oauth_oidc_or_sso?(entry) ||
        public_sign_in_or_up?(entry) ||
        public_auth_step_up?(entry) ||
        public_sign_out?(entry) ||
        public_social?(entry)
    end

    def documented_public_api?(entry)
      public_apple_notification?(entry)
    end

    def public_local_auth_admission?(entry)
      case entry.controller_path
      when %r{\Aauth/(app|org)/unavailable_ceremonies\z}
        get?(entry) && entry.path == "/ceremony" && entry.action == "show"
      when %r{\Avisa/(app|org)/unavailable_ceremonies\z}
        get?(entry) && entry.path == "/ceremony/:binding_ref/confirmation" && entry.action == "show"
      else
        false
      end
    end

    def public_health?(entry)
      get?(entry) && (entry.path.start_with?("/health") || entry.path == "/api/v0/health.json")
    end

    def public_revision?(entry)
      get?(entry) && ["/revision", "/api/v0/revision.json"].include?(entry.path)
    end

    def public_csp_report?(entry) = post?(entry) && entry.path == "/csp-violation-report"

    def public_well_known?(entry) = get?(entry) && entry.path.start_with?("/.well-known/")

    def public_robots_or_sitemap?(entry) = get?(entry) && ["/robots.txt", "/sitemap.xml"].include?(entry.path)

    def public_dbsc?(entry)
      post?(entry) && entry.path == "/dbsc/session" && entry.action == "create" &&
        entry.controller_path.match?(%r{\Avisa/(app|org)/dbsc/sessions\z})
    end

    def public_oauth_oidc_or_sso?(entry)
      entry.path.start_with?("/oauth", "/oidc", "/sso", "/auth/", "/sign/oidc/handoff")
    end

    def public_sign_in_or_up?(entry)
      if entry.path == "/sign/toggle"
        return post?(entry) && entry.action == "create" && entry.controller_path == "auth/app/sign/toggles"
      end

      if entry.path == "/sign/cancellation"
        return entry.verb == "POST" && entry.action == "create" &&
            entry.controller_path.match?(%r{\Aauth/(app|org)/unavailable_ceremonies\z})
      end

      entry.path == "/sign" || entry.path == "/oidc/callback" ||
        entry.path.start_with?("/sign/in", "/sign/up", "/web/v0/in/")
    end

    def public_sign_out?(entry)
      entry.path.start_with?("/sign/out") || entry.controller_path.end_with?("/sign_outs", "/sign/outs")
    end

    def public_auth_step_up?(entry)
      public_first_method_enrollment?(entry) ||
        public_auth_verification?(entry) ||
        public_auth_settings_totp?(entry) ||
        public_visa_sensitive_admission?(entry)
    end

    def public_first_method_enrollment?(entry)
      case entry.controller_path
      when "auth/app/verification/registration/emails"
        base = "/verification/registration/email"
        return get?(entry) && entry.path == "#{base}/edit" if entry.action == "edit"
      when "auth/app/verification/registration/totps"
        base = "/verification/registration/totp"
        return get?(entry) && entry.path == base if entry.action == "show"
      else
        return false
      end

      case entry.action
      when "new" then get?(entry) && entry.path == "#{base}/new"
      when "create" then post?(entry) && entry.path == base
      when "update" then %w(PATCH PUT).include?(entry.verb) && entry.path == base
      else false
      end
    end

    def public_auth_verification?(entry)
      return false unless entry.controller_path.match?(%r{\Aauth/(app|org)/unavailable_ceremonies\z})

      path_pattern, actions =
        case entry.path
        when "/verification"
          [%r{\A/verification\z}, { "show" => %w(GET) }]
        when "/verification/setup/new"
          [%r{\A/verification/setup/new\z}, { "new" => %w(GET) }]
        when "/verification/cancellation"
          [%r{\A/verification/cancellation\z}, { "create" => %w(POST) }]
        when %r{\A/verification/(?:registration/)?handoff\z}
          [%r{\A/verification/(?:registration/)?handoff\z}, { "show" => %w(GET), "create" => %w(POST) }]
        when %r{\A/verification/(?:registration/)?passkey(?:/(?:new|options))?\z}
          [%r{\A/verification/(?:registration/)?passkey(?:/(?:new|options))?\z},
           { "new" => %w(GET), "create" => %w(POST) },]
        when %r{\A/verification/totp(?:/new)?\z}
          return false unless entry.controller_path == "auth/app/unavailable_ceremonies"

          [%r{\A/verification/totp(?:/new)?\z}, { "new" => %w(GET), "create" => %w(POST) }]
        when %r{\A/verification/emails(?:/new|/:id(?:/edit)?)?\z}
          return false unless entry.controller_path == "auth/app/unavailable_ceremonies"

          [%r{\A/verification/emails(?:/new|/:id(?:/edit)?)?\z},
           { "new" => %w(GET), "edit" => %w(GET), "create" => %w(POST), "update" => %w(PATCH PUT) },]
        when "/verification/emails/:email_id/redelivery"
          return false unless entry.controller_path == "auth/app/unavailable_ceremonies"

          [%r{\A/verification/emails/:email_id/redelivery\z}, { "create" => %w(POST) }]
        else
          return false
        end
      route_matches?(entry, path_pattern, actions)
    end

    def public_auth_settings_totp?(entry)
      return false unless entry.controller_path == "auth/app/unavailable_ceremonies"

      path_pattern, actions =
        case entry.path
        when %r{\A/settings/totps(?:/new)?\z}
          [%r{\A/settings/totps(?:/new)?\z}, { "new" => %w(GET), "create" => %w(POST) }]
        when "/settings/totps/enrollment"
          [%r{\A/settings/totps/enrollment\z}, { "create" => %w(POST), "destroy" => %w(DELETE) }]
        when "/settings/totps/handoff"
          [%r{\A/settings/totps/handoff\z}, { "show" => %w(GET), "create" => %w(POST) }]
        when %r{\A/settings/(?:apple|google)(?:/edit)?\z}
          [%r{\A/settings/(?:apple|google)(?:/edit)?\z},
           { "show" => %w(GET), "edit" => %w(GET), "create" => %w(POST), "destroy" => %w(DELETE) },]
        else
          return false
        end
      route_matches?(entry, path_pattern, actions)
    end

    def public_visa_sensitive_admission?(entry)
      path_pattern, actions =
        case entry.controller_path
        when %r{\Avisa/(app|org)/api/v0/sensitive_admissions\z}
          [%r{\A/api/v0/sensitive_admissions\z}, { "create" => %w(POST) }]
        when %r{\Avisa/(app|org)/api/v0/sensitive_admission_sessions\z}
          [%r{\A/api/v0/sensitive_admission_(?:session|confirmation)\z},
           { "create" => %w(POST), "update" => %w(PATCH PUT) },]
        else
          return false
        end

      route_matches?(entry, path_pattern, actions)
    end

    def route_matches?(entry, path_pattern, actions)
      entry.path.match?(path_pattern) && actions.fetch(entry.action, []).include?(entry.verb)
    end

    def public_social?(entry)
      case entry.controller_path
      when "auth/app/unavailable_ceremonies"
        path = %r{\A/social/(?:(?:google|apple)(?:/(?:callback|session|registration))?|failure|link_completion)\z}
      when "auth/org/unavailable_ceremonies"
        path = %r{\A/social/entra(?:/(?:callback|failure|session(?:/new)?))?\z}
      else
        return false
      end
      route_matches?(entry, path, { "show" => %w(GET), "new" => %w(GET), "create" => %w(POST) })
    end

    def public_apple_notification?(entry) = post?(entry) && entry.path == "/apple/notifications"

    def get?(entry) = route_allows?(entry, "GET")

    def post?(entry) = route_allows?(entry, "POST")

    def route_allows?(entry, verb)
      entry.verb.split("|").include?(verb)
    end
  end
end
