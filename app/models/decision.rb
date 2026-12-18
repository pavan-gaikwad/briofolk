# @impl GUEST_COLLABORATION.conversations
# @impl GUEST_COLLABORATION.review
# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.identity
# @impl COLLABORATIVE_MENTIONS.audience
class Decision < ApplicationRecord
  include Mentionable
  def mention_fields = %w[statement]
  include PublicId
  def public_label = statement
  include CollaborationAuthor
  belongs_to :project
  belongs_to :source, polymorphic: true, optional: true
  belongs_to :superseded_by, class_name: "Decision", optional: true
  has_many :decision_changes, class_name: "DecisionChange", dependent: :restrict_with_error
  has_many :comments, as: :commentable, dependent: :destroy
  validates :status, inclusion: { in: %w[active superseded archived] }
  validate do
    errors.add(:superseded_by, "must be another decision in this project") if superseded_by && (superseded_by.project_id != project_id || superseded_by == self)
  end
  validates :statement, presence: true, length: { maximum: 500 }
end
