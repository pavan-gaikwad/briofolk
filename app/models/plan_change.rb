# @impl PROJECT_WORK.history
class PlanChange < ApplicationRecord
  belongs_to :project
  belongs_to :subject, -> { unscope(where: :deleted_at) }, polymorphic: true
  belongs_to :user

  def readonly?
    persisted?
  end
end
