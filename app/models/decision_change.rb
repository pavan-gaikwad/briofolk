# @impl GUEST_COLLABORATION.conversations
# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.identity
# @impl COLLABORATIVE_MENTIONS.audience
class DecisionChange < ApplicationRecord
  delegate :project, to: :decision
  include Mentionable
  def mention_fields = %w[body]
  belongs_to :decision
  belongs_to :user
  validates :action, inclusion: { in: %w[updated superseded archived restored] }
  validates :body, presence: true, length: { maximum: 4000 }
end
