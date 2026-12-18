# @impl STUDIO_FOUNDATION.invites
class Invitation < ApplicationRecord
  include PublicId
  class EmailMismatch < StandardError; end

  belongs_to :studio
  normalizes :email_address, with: ->(value) { value.strip.downcase }
  validates :email_address, format: { with: URI::MailTo::EMAIL_REGEXP }, length: { maximum: 254 }, uniqueness: { scope: :studio_id }
  validate :recipient_is_not_member, on: :issue
  scope :pending, -> { where(accepted_at: nil, revoked_at: nil).where("expires_at > ?", Time.current) }

  def self.find_pending!(token)
    pending.find_by!(token_digest: Digest::SHA256.hexdigest(token.to_s))
  end

  def issue
    token = SecureRandom.urlsafe_base64(32)
    transaction do
      lock! if persisted?
      self.token_digest = Digest::SHA256.hexdigest(token)
      self.expires_at = 7.days.from_now
      self.accepted_at = self.revoked_at = nil
      save(context: :issue) ? token : nil
    end
  end

  def accept!(user, token:)
    studio.with_lock do
      with_lock do
        raise ActiveRecord::RecordNotFound unless accepted_at.nil? && revoked_at.nil? && expires_at.future?
        raise ActiveRecord::RecordNotFound unless token_digest == Digest::SHA256.hexdigest(token.to_s)
        raise EmailMismatch unless user.email_address == email_address || EmailIdentity.where(owner_type: "Membership", owner_id: user.memberships.select(:id), address: email_address).where.not(verified_at: nil).exists?
        studio.memberships.find_or_create_by!(user: user)
        update!(accepted_at: Time.current)
      end
    end
  end

  private
    def recipient_is_not_member
      errors.add(:email_address, "already belongs to a core member") if studio.users.exists?(email_address: email_address) || EmailIdentity.where(owner_type: "Membership", owner_id: studio.memberships.select(:id), address: email_address).where.not(verified_at: nil).exists?
    end
end
