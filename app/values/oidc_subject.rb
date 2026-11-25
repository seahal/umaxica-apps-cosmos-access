# typed: false
# frozen_string_literal: true

module OidcSubject
  module_function

  def for(resource, resource_type:)
    normalize_resource_type(resource_type)
    raw_subject = resource.public_id if resource.respond_to?(:public_id)
    raise ArgumentError, "OIDC subject requires a public_id" if raw_subject.blank?
    raise ArgumentError, "OIDC subject must be a public identifier" if
      public_id_from(raw_subject, resource_type:).blank?

    raw_subject.to_s
  end

  def public_id_from(subject, resource_type:)
    normalize_resource_type(resource_type)
    subject = subject.to_s
    return nil unless subject.match?(/\A[A-Za-z0-9_-]{1,255}\z/)

    subject
  end

  def normalize_resource_type(resource_type)
    case resource_type.to_s
    when "operator", "staff" then "operator"
    when "client" then "client"
    else raise ArgumentError, "unsupported OIDC resource type"
    end
  end
end
