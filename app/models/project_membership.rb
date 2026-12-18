# @impl PRIVATE_PROJECTS.create
# @impl PRIVATE_PROJECTS.access
class ProjectMembership < ApplicationRecord
  include PublicId
  def public_label = user.name_in(project.studio)
  belongs_to :project
  belongs_to :user
  validates :user_id, uniqueness: { scope: :project_id }
end
