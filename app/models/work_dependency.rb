# @impl STUDIO_NOW.dependencies
# @impl STUDIO_NOW.impact
# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.identity
# @impl COLLABORATIVE_MENTIONS.audience
class WorkDependency < ApplicationRecord
  delegate :project, to: :dependent
  include Mentionable
  def mention_fields = %w[explanation]
  include PublicId
  KINDS = { "phases" => Phase, "milestones" => Milestone, "deliverables" => Deliverable, "tasks" => Task }.freeze
  belongs_to :studio
  belongs_to :prerequisite, -> { unscope(where: :deleted_at) }, polymorphic: true
  belongs_to :dependent, -> { unscope(where: :deleted_at) }, polymorphic: true
  belongs_to :user
  belongs_to :removed_by, class_name: "User", optional: true
  attr_readonly :studio_id, :prerequisite_type, :prerequisite_id, :dependent_type, :dependent_id, :user_id, :explanation
  scope :active, -> {
    deleted = Task.unscope(where: :deleted_at).where.not(deleted_at: nil).select(:id)
    where(removed_at: nil)
      .where.not(prerequisite_type: "Task", prerequisite_id: deleted)
      .where.not(dependent_type: "Task", dependent_id: deleted)
  }
  validates :removed_by, presence: true, if: :removed_at
  validates :explanation, length: { maximum: 500 }
  before_validation { studio.lock! if studio&.persisted? }
  validate :valid_edge, on: :create

  def self.key(item)
    [ item.class.name, item.id ]
  end

  def self.complete?(item)
    case item
    when Phase then item.status == "complete"
    when Milestone then item.actual_on.present?
    when Deliverable then item.status == "approved"
    when Task then Task::CLOSED_STATUSES.include?(item.status)
    end
  end

  def self.work_in(studio)
    KINDS.values.flat_map { |klass| klass.joins(:project).where(projects: { studio_id: studio.id }).includes(:project).to_a }
  end

  def remove!(actor:)
    studio.with_lock do
      reload
      update!(removed_at: Time.current, removed_by: actor) unless removed_at
    end
  end

  private
    def valid_edge
      unless prerequisite && dependent && prerequisite.project.studio_id == studio_id && dependent.project.studio_id == studio_id
        errors.add(:base, "Both work items must belong to this studio")
        return
      end
      source = self.class.key(prerequisite)
      target = self.class.key(dependent)
      edges = self.class.active.where(studio_id: studio_id).pluck(:prerequisite_type, :prerequisite_id, :dependent_type, :dependent_id)
      errors.add(:base, "This dependency already exists") if edges.include?(source + target)
      # Edges point from prerequisite to dependent; the studio lock prevents opposite concurrent additions.
      graph = edges.group_by { |row| row.first(2) }.transform_values { |rows| rows.map { |row| row.last(2) } }
      pending = [ target ]
      seen = Set.new
      until pending.empty?
        cursor = pending.pop
        if cursor == source
          errors.add(:base, "A dependency cannot create a cycle or refer to itself")
          break
        end
        next unless seen.add?(cursor)
        pending.concat(graph.fetch(cursor, []))
      end
    end
end
