# @impl REPEAT_COLLABORATION.return
class GuestReturnLink < ApplicationRecord
  belongs_to :engagement

  def self.issue_for(engagement)
    engagement.with_lock do
      return unless engagement.live? && engagement.accepted_at
      token = SecureRandom.urlsafe_base64(32)
      engagement.guest_return_links.where("expires_at <= ?", Time.current).delete_all
      create!(engagement: engagement, token_digest: Digest::SHA256.hexdigest(token), expires_at: [ 15.minutes.from_now, engagement.access_until ].min)
      token
    end
  end

  def self.from_token!(token)
    where("expires_at > ?", Time.current).find_by!(token_digest: Digest::SHA256.hexdigest(token.to_s)).tap do |link|
      raise ActiveRecord::RecordNotFound unless link.engagement.live? && link.engagement.accepted_at
    end
  end

  def redeem!
    engagement.with_lock do
      lock!
      raise ActiveRecord::RecordNotFound unless expires_at.future? && engagement.live? && engagement.accepted_at
      guest_session = engagement.guest_sessions.create!(expires_at: [ 30.days.from_now, engagement.access_until ].min)
      destroy!
      guest_session
    end
  end
end
