# @impl COLLABORATIVE_MENTIONS.identity
# @impl GUEST_COLLABORATION.conversations
class Comment < ApplicationRecord
  include Mentionable
  belongs_to :project
  belongs_to :commentable, -> { unscope(where: :deleted_at) }, polymorphic: true
  include CollaborationAuthor
  validates :body, presence: true, length: { maximum: 4000 }
  validate do
    supported = commentable.is_a?(BoardPost) || commentable.is_a?(Decision) || commentable.is_a?(Task) || (commentable.is_a?(Artifact) && commentable.owner_type == "Project")
    errors.add(:commentable, "must belong to this project") unless supported && commentable.project == project
  end

  validate do
    if engagement && !(shared_discussion? && engagement.kind == "client" && engagement.live? && engagement.accepted_at? &&
        EngagementProject.exists?(engagement_id: engagement_id, project_id: project_id))
      errors.add(:engagement, "cannot comment on this item")
    end
  end
  after_create { Notification.publish(self) if shared_discussion? }

  def mention_studio = project&.studio

  def shared_discussion?
    (commentable.is_a?(BoardPost) || commentable.is_a?(Task)) && commentable.visible_to_clients? &&
      !commentable.try(:deleted_at?) && project&.studio&.client_item_visibility_enabled?
  end

  def subject_label
    return commentable.statement if commentable.is_a?(Decision)
    (commentable.is_a?(Task) || commentable.is_a?(BoardPost)) ? commentable.title : commentable.label
  end
end
