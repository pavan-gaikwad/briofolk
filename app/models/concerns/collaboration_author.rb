# @impl GUEST_COLLABORATION.conversations
module CollaborationAuthor
  extend ActiveSupport::Concern
  included do
    belongs_to :user, optional: true
    belongs_to :engagement, optional: true
    validate { errors.add(:base, "Exactly one author is required") unless user_id.present? ^ engagement_id.present? }
  end

  def author_name
    return engagement.person.name unless user
    context_project = if respond_to?(:project) then project
    elsif respond_to?(:submission) then submission.project
    end
    user.name_in(context_project&.studio)
  end
end
