# @impl MONEY_TRACKING.lines
# @impl MONEY_TRACKING.settlements
# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.identity
# @impl COLLABORATIVE_MENTIONS.audience
class MoneyEntry < ApplicationRecord
  include Mentionable
  def persisted_mention_references = mention_references.reject { |ref| ref["field"] == "change_note" }
  def mention_fields = %w[title change_note]
  include PublicId
  def public_label = title
  belongs_to :project
  belongs_to :engagement, optional: true
  belongs_to :phase, optional: true
  belongs_to :person, optional: true
  has_many :settlements, dependent: :restrict_with_error
  has_many :money_changes, dependent: :restrict_with_error
  attr_readonly :project_id, :engagement_id, :phase_id, :person_id, :direction
  attr_accessor :actor, :change_note
  validates :title, presence: true, length: { maximum: 140 }
  validates :direction, inclusion: { in: %w[cost income] }
  before_validation do
    if new_record?
      project.studio.lock! if project
    else
      self.class.where(id: id).lock.pick(:id)
      settlements.reset
    end
  end
  validate :valid_money
  after_save :record_changes

  scope :for_projects, ->(ids) { where(engagement_id: nil, project_id: ids).or(where(engagement_id: Engagement.for_projects(ids).select(:id))) }

  def scoped_amounts(project_ids)
    unless engagement
      return { planned: 0, committed: nil, paid: 0, outstanding: 0 } unless project_ids.include?(project_id)
      return { planned: planned_amount || 0, committed: committed_value, paid: paid, outstanding: outstanding }
    end
    costs = engagement.cost_allocations
    allocated = costs.slice(*project_ids).values.sum
    allocated_paid = engagement.paid_allocations(paid).slice(*project_ids).values.sum
    plan = if engagement.engagement_projects.size == 1 && engagement.allocation_mode != "unallocated"
      project_ids.include?(engagement.engagement_projects.first.project_id) ? planned_amount || 0 : 0
    else
      engagement.paid_allocations(planned_amount || 0).slice(*project_ids).values.sum
    end
    { planned: plan, committed: costs.empty? ? nil : allocated, paid: allocated_paid, outstanding: allocated - allocated_paid }
  end

  def self.valid_amount?(value, positive: false)
    value.present? && value.to_s.match?(/\A\d+(\.\d{1,2})?\z/) && BigDecimal(value.to_s) < 10_000_000_000 && (!positive || BigDecimal(value.to_s).positive?)
  end

  def self.valid_date?(value)
    value.is_a?(Date) || (value.to_s.match?(/\A\d{4}-\d{2}-\d{2}\z/) && Date.iso8601(value.to_s))
  rescue Date::Error
    false
  end

  def committed_value
    engagement ? engagement.agreed_amount : committed_amount
  end

  def paid
    settlements.select { |settlement| settlement.persisted? && !settlement.reversed_at }.sum(&:amount)
  end

  def outstanding
    (committed_value || 0) - paid
  end

  def state
    return planned_amount ? "planned" : "unpriced" if committed_value.nil?
    return "settled" if outstanding.zero?
    return "partial" if paid.positive?
    "committed"
  end

  def due?
    due_on && due_on <= project.studio.today && outstanding.positive?
  end

  def settle!(attributes, actor:)
    # Mention validation takes the studio lock; always acquire it before the entry lock.
    project.studio.with_lock do
      with_lock do
        # Reload the canonical agreement after taking the obligation lock.
        engagement&.reload
        settlements.reset
        existing = settlements.find_by(request_key: attributes[:request_key])
        candidate = settlements.new(attributes.merge(user: actor))
        candidate.validate
        raise ActiveRecord::RecordInvalid, candidate if candidate.errors.any?
        if existing
          return existing if candidate.attributes.slice("amount", "occurred_on", "reference") == existing.attributes.slice("amount", "occurred_on", "reference")
          candidate.errors.add(:base, "This request identifier was already used for different payment details")
          raise ActiveRecord::RecordInvalid, candidate
        end
        candidate.errors.add(:amount, "exceeds the outstanding commitment") if candidate.amount && candidate.amount > outstanding
        raise ActiveRecord::RecordInvalid, candidate if candidate.errors.any?
        candidate.save!
        candidate
      end
    end
  end

  def reverse!(settlement, actor:, reason:, mention_references: nil)
    # Mention validation takes the studio lock; always acquire it before the entry lock.
    project.studio.with_lock do
      with_lock do
        raise ActiveRecord::RecordNotFound unless settlement.money_entry_id == id
        settlement.reload
        return settlement if settlement.reversed_at
        settlement.mention_references = mention_references if mention_references
        settlement.update!(reversed_at: Time.current, reversed_by: actor, reversal_reason: reason)
        settlement
      end
    end
  end

  private
    def valid_money
      %w[planned_amount committed_amount].each do |field|
        raw = public_send("#{field}_before_type_cast")
        errors.add(field, "must be a nonnegative amount with up to two decimal places") if raw.present? && !self.class.valid_amount?(raw)
      end
      errors.add(:base, "Enter a planned or committed amount") if !engagement && planned_amount.nil? && committed_amount.nil?
      errors.add(:engagement, "must match this project's cost, phase and person") if engagement && (engagement.project_id != project_id || direction != "cost" || phase_id != engagement.phase_id || person_id != engagement.person_id)
      errors.add(:committed_amount, "is managed from the engagement agreement") if engagement && committed_amount.present?
      errors.add(:phase, "must belong to this project") if phase && phase.project_id != project_id
      errors.add(:person, "must belong to this studio") if person && person.studio_id != project.studio_id
      errors.add(:due_on, "must be a valid date") if due_on_before_type_cast.present? && !self.class.valid_date?(due_on_before_type_cast)
      if persisted?
        errors.add(:change_note, "is required (up to 500 characters)") unless change_note.present? && change_note.length <= 500
        errors.add(:base, "A core member is required") unless actor || Current.user
        errors.add(:committed_amount, "cannot be below settled money") if !engagement && (committed_amount || 0) < paid
      elsif !engagement && !(actor || Current.user)
        errors.add(:base, "A core member is required")
      end
    end

    def record_changes
      details = saved_changes.slice("title", "planned_amount", "committed_amount", "due_on").transform_values { |values| values.map { |value| value&.to_s } }
      money_changes.create!(user: actor || Current.user, note: change_note.presence || "Initial record", details: details, mention_references: mention_references.select { |ref| ref["field"] == "change_note" }.map { |ref| ref.merge("field" => "note") }) if details.any?
    end
end
