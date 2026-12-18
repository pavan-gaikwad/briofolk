# @impl PROJECT_WORK.structure
# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.identity
# @impl COLLABORATIVE_MENTIONS.audience
class Milestone < ApplicationRecord
  include Mentionable
  def mention_fields = %w[title]
  include PublicId
  include PhaseScoped
  def public_label = title
end
