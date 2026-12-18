# @impl COLLABORATIVE_MENTIONS.identity
# @impl PROJECT_WORK.structure
module PhaseScoped
  extend ActiveSupport::Concern
  included do
    include PlannedDates
    belongs_to :project
    belongs_to :phase, optional: true
    attr_readonly :project_id
    validates :title, presence: true, length: { maximum: 140 }
    validate do
      errors.add(:phase, "must belong to this project") if phase && phase.project_id != project_id
    end
  end
end
