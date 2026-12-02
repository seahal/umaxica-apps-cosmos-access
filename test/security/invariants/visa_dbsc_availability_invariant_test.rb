# frozen_string_literal: true

require "test_helper"
require "prism"

class VisaDbscAvailabilityInvariantTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  DBSC_SOURCES = %w(
    app/controllers/concerns/op_browser_session_request.rb
    app/controllers/concerns/sign_dbsc_registration_endpoint.rb
    app/controllers/visa/app/dbsc/sessions_controller.rb
    app/controllers/visa/org/dbsc/sessions_controller.rb
    app/lib/dbsc_proof_verifier.rb
    app/models/concerns/dbsc_bindable.rb
    app/operations/auth_refresh_token_issuer.rb
    app/services/dbsc_record_adapter.rb
    app/services/dbsc_registration_service.rb
    app/services/dbsc_verification_service.rb
  ).freeze
  SETTING_CONSTANTS = %i(ENV FeatureFlags Flipper Settings).freeze
  SETTING_CALLS = %i(config configuration credentials creds enabled? env feature_enabled? settings).freeze

  test "Visa DBSC offer, registration, renewal and enforcement do not read availability settings" do
    offenders =
      DBSC_SOURCES.flat_map do |path|
        source = Rails.root.join(path).read
        # This expression only advertises the Secure cookie attribute.
        source = source.sub('("Secure" if Rails.env.production?),', "")
        configuration_reads(Prism.parse(source).value, path)
      end

    {
      "app/controllers/concerns/base_fapi_authorization_result.rb" => :redirect_completed_base_authorization,
      "app/controllers/concerns/visa_root_cookie_delivery.rb" => :set_root_cookies!,
    }.each do |path, entry_point|
      source = Prism.parse_file(Rails.root.join(path).to_s).value
      definitions = nodes(source).grep(Prism::DefNode).select { |node| node.name == entry_point }

      assert_equal [entry_point], definitions.map(&:name)
      offenders.concat(configuration_reads(definitions.sole, path))
    end

    assert_empty offenders
    assert_empty FeatureFlags.names.grep(/dbsc|device_bound_session/i)
  end

  private

  def configuration_reads(root, path)
    nodes(root).filter_map do |node|
      setting =
        case node
        when Prism::ConstantReadNode, Prism::ConstantPathNode then SETTING_CONSTANTS.include?(node.name)
        when Prism::CallNode then SETTING_CALLS.include?(node.name)
        end
      "#{path}:#{node.location.start_line}" if setting
    end
  end

  def nodes(root)
    pending = [root]
    result = []
    until pending.empty?
      node = pending.pop
      result << node
      pending.concat(node.compact_child_nodes)
    end
    result
  end
end
