# @impl PROJECT_WORK.structure
# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.identity
# @impl COLLABORATIVE_MENTIONS.audience
class Phase < ApplicationRecord
  include Mentionable
  def mention_fields = %w[title]
  include PublicId
  def public_label = title
  include PlannedDates
  self.planned_date_fields = %w[starts_on target_on]
  STATUSES = %w[not_started active waiting complete].freeze
  belongs_to :project
  attr_readonly :project_id
  validates :title, presence: true, length: { maximum: 140 }
  validates :status, inclusion: { in: STATUSES }
  validates :position, numericality: { only_integer: true, in: 0..999 }
  validate do
    errors.add(:target_on, "must be on or after the start date") if starts_on && target_on && target_on < starts_on
  end
end
