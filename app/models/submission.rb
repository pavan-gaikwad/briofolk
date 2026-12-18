# @impl GUEST_COLLABORATION.review
# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.identity
# @impl COLLABORATIVE_MENTIONS.audience
class Submission < ApplicationRecord
  include Mentionable
  def mention_fields = %w[body]
  include CollaborationAuthor
  # @impl REPEAT_COLLABORATION.notifications
  after_create { Notification.publish(self) }
  belongs_to :deliverable
  has_many :artifacts, as: :owner, dependent: :restrict_with_error
  has_one :review, dependent: :restrict_with_error
  validates :body, length: { maximum: 4000 }
  validate { errors.add(:base, "Include a file or link") if artifacts.empty? }
  delegate :project, to: :deliverable
end
