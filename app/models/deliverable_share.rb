# @impl GUEST_COLLABORATION.sharing
class DeliverableShare < ApplicationRecord
  belongs_to :engagement
  belongs_to :deliverable
  validate do
    errors.add(:deliverable, "must belong to an attached project") unless engagement && deliverable && engagement.project_ids.include?(deliverable.project_id)
  end
end
