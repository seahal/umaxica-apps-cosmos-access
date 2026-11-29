# typed: false
# frozen_string_literal: true

class OpAppGrant < OpBaseAppRecord
  include RpSession

  before_validation :generate_public_id, on: :create
  before_validation :refresh_generated_public_id_after_collision, on: :create
  before_validation :bind_device_session_from_parent_token, on: :create
  before_validation :bind_subject_from_parent_token, on: :create
  before_validation :ensure_public_id, on: :create
  before_create :generate_public_id
  around_create :retry_public_id_collision
  validate :public_id_immutable_after_create, on: :update

  validates :public_id, presence: true, length: { is: PublicId::GENERATION_SIZE }, uniqueness: true

  has_many :step_up_contexts, class_name: "ClientStepUpContext", foreign_key: :grant_id,
                              inverse_of: :grant, dependent: :restrict_with_error
  has_many :step_up_commits, class_name: "ClientStepUpCommit", foreign_key: :grant_id,
                             inverse_of: :grant, dependent: :restrict_with_error
  has_many :authority_stop_participants,
           class_name: "OpAppAuthorityStopParticipant",
           foreign_key: :grant_id,
           inverse_of: :grant,
           dependent: :restrict_with_error
  has_many :authority_stop_grant_targets,
           class_name: "OpAppAuthorityStopGrantTarget",
           foreign_key: :grant_id,
           inverse_of: :grant,
           dependent: :restrict_with_error

  has_one :logout_hint, class_name: "OpAppGrantLogoutHint", foreign_key: :grant_id, inverse_of: :grant,
                        dependent: :destroy

  has_many :step_up_refresh_credentials,
           class_name: "OpAppStepUpRefreshCredential",
           foreign_key: :grant_id,
           inverse_of: :grant,
           dependent: :delete_all

  belongs_to :client_device_session, class_name: "ClientDeviceSession", foreign_key: :device_session_id,
                                     inverse_of: :op_app_grants
  # Historical issuance reference. The root may be physically purged while this grant remains;
  # the device session is the live authority and the root/device match is checked at creation.

  attr_readonly :client_token_id, :device_session_id
  validates :client_token_id, presence: true
  validates :subject_public_id, presence: true, length: { maximum: 255 }
  validate :creating_root_matches_device, on: :create

  validates :public_id, presence: true, uniqueness: true, length: { maximum: 21 }
  # WU-17: written at issuance from the actor (roots) or the root (grants); never defaulted.
  validates :authentication_epoch, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :oidc_client_id, presence: true, length: { maximum: 64 }
  validates :device_session_id, uniqueness: { scope: :oidc_client_id, conditions: -> { where(revoked_at: nil) } },
                                if: -> { revoked_at.nil? }
  validates :last_logout_status, inclusion: { in: RpSession::LOGOUT_STATUSES }, allow_nil: true
  validates :refresh_token_digest, uniqueness: true, allow_nil: true

  scope :currently_usable_at,
        ->(now = Time.current) do
          where(revoked_at: nil)
            .where(arel_table[:refresh_token_expires_at].eq(nil).or(arel_table[:refresh_token_expires_at].gt(now)))
        end

  public

  # The code redeemer holds the device, root, and grant locks. A response can be lost after
  # redemption, so keep the current credential until the RP first uses a successor.
  def stage_step_up_refresh_token!(now:)
    deadline = refresh_token_expires_at
    unless active?(now) && deadline.to_i > now.to_i
      raise RpSession::IssuanceRejected, "RP refresh credential is no longer active"
    end

    raw_token, verifier = generate_refresh_token(public_id:)
    step_up_refresh_credentials.where(expires_at: ..now).delete_all
    step_up_refresh_credentials.create!(verifier_digest: encoded_refresh_token_digest(verifier), expires_at: deadline)
    [raw_token, deadline]
  end

  def pending_step_up_refresh_credential(verifier, now:)
    step_up_refresh_credentials.where("expires_at > ?", now)
      .find_by(verifier_digest: encoded_refresh_token_digest(verifier))
  end

  def refresh_credential_matches?(verifier, now:)
    super || pending_step_up_refresh_credential(verifier, now:).present?
  end

  # The refresh issuer holds the same locks. Keep independent successors until they are used
  # or expire, because concurrent callbacks can arrive at the RP in a different order.
  def activate_step_up_refresh_credential!(credential, now:)
    update!(
      refresh_token_digest: credential.verifier_digest,
      previous_refresh_token_digest: refresh_token_digest,
      refresh_token_rotated_at: now,
      refresh_generation: refresh_generation + 1,
    )
    credential.destroy!
  end

  private

  def creating_root_matches_device
    return if client_token_id.blank?

    root = ClientToken.find_by(id: client_token_id)
    return errors.add(:client_token_id, :invalid) unless root
    return if root.device_session_id == device_session_id

    errors.add(:device_session_id, :invalid)
  end

  def bind_device_session_from_parent_token
    return if device_session_id.present?

    token = ClientToken.find_by(id: client_token_id)
    self.device_session_id = token&.device_session_id
  end

  # The grant's subject is its root's; the composite foreign key admits no other value.
  def bind_subject_from_parent_token
    self.subject_public_id = ClientToken.find_by(id: client_token_id)&.subject_public_id
  end

  def parent_association_name
    :client_device_session
  end
end
