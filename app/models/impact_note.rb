# @impl STUDIO_NOW.impact
# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.identity
# @impl COLLABORATIVE_MENTIONS.audience
class ImpactNote < ApplicationRecord
  include Mentionable
  def mention_fields = %w[body]
  belongs_to :project
  belongs_to :subject, -> { unscope(where: :deleted_at) }, polymorphic: true
  belongs_to :user
  validates :body, presence: true, length: { maximum: 1000 }
  validate do
    errors.add(:subject, "must be work in this project") unless WorkDependency::KINDS.values.include?(subject&.class) && subject.project_id == project_id
  end

  def readonly?
    persisted?
  end
end
