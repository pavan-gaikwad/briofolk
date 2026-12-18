class EngagementProject < ApplicationRecord
  belongs_to :engagement, inverse_of: :engagement_projects
  belongs_to :project
  validates :project_id, uniqueness: { scope: :engagement_id }
  validate do
    errors.add(:project, "must belong to the engagement's studio") unless project&.studio_id == engagement&.studio_id
    raw = allocated_amount_before_type_cast
    errors.add(:allocated_amount, "must be a nonnegative amount with up to two decimal places") if raw.present? && !MoneyEntry.valid_amount?(raw)
  end
end
