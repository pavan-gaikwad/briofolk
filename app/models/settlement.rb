# @impl MONEY_TRACKING.settlements
# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.identity
# @impl COLLABORATIVE_MENTIONS.audience
class Settlement < ApplicationRecord
  delegate :project, to: :money_entry
  include Mentionable
  def mention_fields = %w[reference reversal_reason]
  belongs_to :money_entry
  belongs_to :user
  belongs_to :reversed_by, class_name: "User", optional: true
  attr_readonly :money_entry_id, :user_id, :amount, :occurred_on, :reference, :request_key
  validates :reference, length: { maximum: 200 }
  validates :request_key, format: { with: /\A[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\z/ }
  validates :reversal_reason, presence: true, length: { maximum: 500 }, if: :reversed_at
  validates :reversed_by, presence: true, if: :reversed_at
  validate do
    errors.add(:amount, "must be positive with up to two decimal places") unless MoneyEntry.valid_amount?(amount_before_type_cast, positive: true)
    errors.add(:occurred_on, "must be a valid date no later than today") unless money_entry && MoneyEntry.valid_date?(occurred_on_before_type_cast) && occurred_on <= money_entry.project.studio.today
  end
end
