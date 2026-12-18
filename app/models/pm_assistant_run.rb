# @impl PM_ASSISTANT.quota
class PmAssistantRun < ApplicationRecord
  STATUSES = %w[running completed confirmed failed rate_limited cancelled].freeze
  belongs_to :studio
  belongs_to :user
  belongs_to :pm_assistant_thread, optional: true
  validates :pm_assistant_thread, presence: true, on: :create
  validates :status, inclusion: { in: STATUSES }
  validate do
    if pm_assistant_thread && [ studio_id, user_id ] != [ pm_assistant_thread.studio_id, pm_assistant_thread.user_id ]
      errors.add(:pm_assistant_thread, "must belong to this user and studio")
    end
  end

  def self.monthly_used_for(studio)
    start = Time.current.in_time_zone(studio.time_zone).beginning_of_month
    where(studio: studio, created_at: start...start.next_month, status: %w[running completed confirmed]).count
  end
end
