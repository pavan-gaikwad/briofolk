# @impl GUEST_COLLABORATION.review
# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.identity
# @impl COLLABORATIVE_MENTIONS.audience
class Review < ApplicationRecord
  delegate :project, to: :submission
  include Mentionable
  def mention_fields = %w[body]
  include CollaborationAuthor
  # @impl REPEAT_COLLABORATION.notifications
  after_create { Notification.publish(self) }
  belongs_to :submission
  validates :outcome, inclusion: { in: %w[approved changes_requested] }
  validates :body, length: { maximum: 4000 }
  validates :body, presence: true, if: -> { outcome == "changes_requested" }
end
