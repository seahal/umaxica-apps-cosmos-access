# frozen_string_literal: true

class OperatorAuthCeremonyPasskeyEvidence < OpBaseOrgRecord
  belongs_to :operator_auth_ceremony_session, inverse_of: false

  validates :subject_ref, presence: true, length: { is: 16 },
                          format: { with: ClientAuthCredentialRecordJwt::SUBJECT_FORMATS.fetch(:org) }
  validates :authentication_epoch, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  public

  def readonly? = persisted?
end
