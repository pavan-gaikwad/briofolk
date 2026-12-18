# @impl STUDIO_FOUNDATION.shell
class ProjectPreference < ApplicationRecord
  belongs_to :user
  belongs_to :project
end
