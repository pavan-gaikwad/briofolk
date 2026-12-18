class EmailIdentity < ApplicationRecord
  belongs_to :owner, polymorphic: true
  belongs_to :requested_by, class_name: "User"
  normalizes :address, with: ->(value) { value.strip.downcase }
  validates :address, format: { with: URI::MailTo::EMAIL_REGEXP }, length: { maximum: 254 }
  validates :owner_type, inclusion: { in: %w[Studio Membership] }
  before_validation do
    self.verified_at = self.token_digest = self.expires_at = nil if will_save_change_to_address?
  end

  def studio
    owner.is_a?(Studio) ? owner : owner.studio
  end

  def issue!(address:, user:)
    token = SecureRandom.urlsafe_base64(32)
    with_lock do
      self.address = address
      self.requested_by = user
      self.verified_at = nil
      save!
      update!(token_digest: Digest::SHA256.hexdigest(token), expires_at: 24.hours.from_now)
    end
    token
  end

  def verify!(token, user:)
    with_lock do
      raise ActiveRecord::RecordNotFound unless requested_by_id == user.id && expires_at&.future? && token_digest.present? && ActiveSupport::SecurityUtils.secure_compare(token_digest, Digest::SHA256.hexdigest(token.to_s))
      update!(verified_at: Time.current, token_digest: nil, expires_at: nil)
    end
  end
end
