# @impl MONEY_TRACKING.lines
# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.identity
# @impl COLLABORATIVE_MENTIONS.audience
class MoneyChange < ApplicationRecord
  delegate :project, to: :money_entry
  include Mentionable
  def mention_fields = %w[note]
  belongs_to :money_entry
  belongs_to :user, optional: true
  def readonly?
    persisted?
  end
end
