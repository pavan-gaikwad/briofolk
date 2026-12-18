# @impl PM_ASSISTANT.policy
class PmAssistantThread < ApplicationRecord
  include PublicId
  belongs_to :studio
  belongs_to :user
  belongs_to :project, optional: true
  has_many :pm_assistant_runs, dependent: :nullify
  attr_readonly :studio_id, :user_id
  attribute :last_active_at, default: -> { Time.current }
  validates :title, length: { maximum: 140 }
  validate do
    errors.add(:user, "must belong to the studio") unless studio&.memberships&.exists?(user_id: user_id)
    errors.add(:project, "must belong to the studio") if project && project.studio_id != studio_id
  end

  def issue_confirmation!(tool_name:, arguments:, summary:, details: {})
    token = SecureRandom.urlsafe_base64(32)
    with_lock do
      update!(pending_confirmation: { token_digest: Digest::SHA256.hexdigest(token), tool_name: tool_name,
        arguments: arguments, summary: summary, details: details, expires_at: 10.minutes.from_now.iso8601(6) })
    end
    token
  end

  def signed_pending_card
    payload = pending_confirmation
    return unless payload && Time.iso8601(payload.fetch("expires_at")).future?

    identity = { "card" => Digest::SHA256.hexdigest(payload.fetch("token_digest")) }
    token = PmAgent::Runner.verifier.generate(identity, purpose: public_id, expires_at: Time.iso8601(payload.fetch("expires_at")))
    payload.slice("summary", "tool_name", "details", "expires_at").merge("token" => token)
  end

  def verify_and_consume_confirmation!(raw_token)
    with_lock do
      payload = pending_confirmation
      next unless payload
      if Time.iso8601(payload.fetch("expires_at")) <= Time.current
        update!(pending_confirmation: nil)
        next
      end
      digest = payload.fetch("token_digest")
      valid = case raw_token
      when String then ActiveSupport::SecurityUtils.secure_compare(digest, Digest::SHA256.hexdigest(raw_token))
      when Hash then ActiveSupport::SecurityUtils.secure_compare(Digest::SHA256.hexdigest(digest), raw_token.fetch("card", ""))
      end
      next unless valid
      update!(pending_confirmation: nil)
      payload.except("token_digest")
    end
  end

  def clear_confirmation!
    with_lock { update!(pending_confirmation: nil) }
  end
end
