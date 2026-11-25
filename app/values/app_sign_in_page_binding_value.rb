# frozen_string_literal: true

# The page marker distinguishes browser history from the current admission. The admission Cookie
# and the existing authorization checks remain the authority for every request.
module AppSignInPageBindingValue
  module_function

  def parameters(session)
    reference = session[BaseFapiAuthAdmission::SESSION_KEY]
    return {} unless reference.is_a?(String) && reference.present?

    { ceremony: Digest::SHA256.hexdigest(reference) }
  end

  def matches?(session, marker)
    expected = parameters(session)[:ceremony]
    expected && marker.is_a?(String) && ActiveSupport::SecurityUtils.secure_compare(expected, marker)
  end
end
