# @impl GUEST_COLLABORATION.engagements
# @impl GUEST_COLLABORATION.access
# @impl STUDIO_CLIENTS.ui
# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.identity
# @impl COLLABORATIVE_MENTIONS.audience
class Engagement < ApplicationRecord
  include Mentionable
  def mention_fields = %w[brief session_details terms money_note]
  def persisted_mention_references = mention_references.reject { |ref| ref["field"] == "money_note" }
  def mention_people_for(field)
    field == "money_note" ? mentionable_people.where(user_id: project.studio.memberships.select(:user_id)) : super
  end
  include PublicId
  def public_label = person.name
  belongs_to :studio
  belongs_to :project
  has_many :engagement_projects, autosave: true, dependent: :destroy, inverse_of: :engagement
  has_many :projects, through: :engagement_projects
  before_validation { self.studio ||= project&.studio }
  before_validation :default_project_scope
  validates :allocation_mode, inclusion: { in: %w[equal custom unallocated] }
  validate :valid_allocations
  belongs_to :person
  belongs_to :phase, optional: true
  has_many :guest_return_links, dependent: :delete_all
  has_many :guest_sessions, dependent: :delete_all
  has_many :deliverable_shares, dependent: :destroy
  has_many :deliverables, through: :deliverable_shares
  has_many :artifacts, as: :owner, dependent: :restrict_with_error
  has_one :money_entry, dependent: :restrict_with_error
  attr_accessor :money_actor, :money_note
  before_validation :validate_agreement_money
  after_save :record_agreement_money
  has_one :conversation, dependent: :restrict_with_error
  attr_readonly :studio_id, :project_id, :person_id, :phase_id, :kind
  validates :role, presence: true, length: { maximum: 100 }
  validates :kind, inclusion: { in: %w[collaborator client] }
  validates :brief, :terms, length: { maximum: 4000 }
  validates :session_details, length: { maximum: 1000 }
  validates :access_until, presence: true
  validates :currency, format: { with: /\A[A-Z]{3}\z/ }
  validates :agreed_amount, numericality: { greater_than_or_equal_to: 0, less_than: 10_000_000_000 }, allow_nil: true
  validate :valid_scope_and_dates
  after_create { create_conversation!(project: project, title: role) }

  scope :for_projects, ->(ids) { where(id: EngagementProject.where(project_id: ids).select(:engagement_id)) }

  # @impl GUEST_COLLABORATION.assigned_tasks
  def assigned_tasks
    Task.where(project_id: engagement_projects.select(:project_id), assignee_id: person_id)
      .includes(:project, :phase)
      .order(Arel.sql("CASE WHEN status IN ('done', 'not_doing') THEN 1 ELSE 0 END, target_on ASC NULLS LAST"), :position, :id)
  end

  # @impl GUEST_COLLABORATION.room
  def client_items_visible?
    kind == "client" && live? && accepted_at.present? && studio.client_item_visibility_enabled?
  end

  def client_board_posts
    return BoardPost.none unless client_items_visible?
    BoardPost.where(project_id: engagement_projects.select(:project_id), visible_to_clients: true).includes(:project, :user).ordered
  end

  def client_visible_tasks
    return Task.none unless client_items_visible?
    Task.where(project_id: engagement_projects.select(:project_id), visible_to_clients: true)
      .includes(:project, :phase, comments: [ :user, { engagement: :person } ])
      .order(Arel.sql("CASE WHEN status IN ('done', 'not_doing') THEN 1 ELSE 0 END, target_on ASC NULLS LAST"), :position, :id)
  end

  def client_visible_artifacts
    return Artifact.none unless client_items_visible?
    Artifact.where(owner_type: "Project", owner_id: engagement_projects.select(:project_id), visible_to_clients: true)
      .with_attached_file.includes(:owner).order(created_at: :desc, id: :desc)
  end

  def configure_projects(ids:, mode:, amounts: {})
    ids = (Array(ids).reject(&:blank?).map(&:to_s) + [ project_id.to_s ]).uniq
    scope = studio.projects
    scope = scope.visible_to(Current.user) if Current.user
    selected = scope.where(id: ids).to_a
    raise ActiveRecord::RecordNotFound unless selected.size == ids.size
    @allocation_before = allocation_snapshot if persisted?
    self.allocation_mode = mode
    engagement_projects.each { |row| row.mark_for_destruction unless ids.include?(row.project_id.to_s) }
    selected.each do |item|
      row = engagement_projects.find { |entry| entry.project_id == item.id } || engagement_projects.build(project: item)
      row.allocated_amount = mode == "custom" ? amounts[item.id.to_s] : nil
    end
  end

  def allocation_snapshot
    { mode: allocation_mode, projects: engagement_projects.reject(&:marked_for_destruction?).sort_by(&:project_id).map { |row| [ row.project_id, row.allocated_amount&.to_s ] } }
  end

  def cost_allocations
    return {} if allocation_mode == "unallocated" || agreed_amount.nil?
    rows = engagement_projects.reject(&:marked_for_destruction?).sort_by(&:project_id)
    return {} if rows.empty?
    return rows.to_h { |row| [ row.project_id, row.allocated_amount || 0.to_d ] } if allocation_mode == "custom"
    cents, remainder = (agreed_amount * 100).to_i.divmod(rows.size)
    rows.each_with_index.to_h { |row, index| [ row.project_id, (cents + (index < remainder ? 1 : 0)).to_d / 100 ] }
  end

  def paid_allocations(paid)
    costs = cost_allocations
    return costs.transform_values { 0.to_d } if costs.empty? || !agreed_amount&.positive?
    # Allocate whole cents; largest remainders keep project totals equal to the one payment ledger.
    fractions = costs.transform_values { |amount| paid * 100 * amount / agreed_amount }
    cents = fractions.transform_values(&:floor)
    remainder = (paid * 100).to_i - cents.values.sum
    fractions.keys.sort_by { |id| [ -(fractions[id] - cents[id]), id ] }.first(remainder).each { |id| cents[id] += 1 }
    cents.transform_values { |amount| amount.to_d / 100 }
  end

  def kind_label
    kind == "client" ? "Reviewer" : "Collaborator"
  end

  def kind_description
    kind == "client" ? "Reviewer — reviews work" : "Collaborator — submits work"
  end

  def live?
    closed_at.nil? && access_until&.future?
  end

  def with_access_write_lock(&block)
    studio.with_lock { with_lock(&block) }
  end

  def issue!
    with_access_write_lock do
      raise ActiveRecord::RecordNotFound unless live?
      token = SecureRandom.urlsafe_base64(32)
      update!(token_digest: Digest::SHA256.hexdigest(token), invite_expires_at: [ 7.days.from_now, access_until ].min, accepted_at: nil)
      guest_return_links.delete_all
      guest_sessions.delete_all
      token
    end
  end

  def self.from_token!(token)
    find_by!(token_digest: Digest::SHA256.hexdigest(token.to_s)).tap do |engagement|
      raise ActiveRecord::RecordNotFound unless engagement.live? && engagement.accepted_at.nil? && engagement.invite_expires_at&.future?
    end
  end

  def accept!(token)
    with_access_write_lock do
      raise ActiveRecord::RecordNotFound unless live? && accepted_at.nil? && invite_expires_at&.future? && token_digest == Digest::SHA256.hexdigest(token.to_s)
      update!(accepted_at: Time.current, token_digest: nil)
      guest_sessions.create!(expires_at: [ 30.days.from_now, access_until ].min)
    end
  end

  def close!
    with_access_write_lock do
      update!(closed_at: closed_at || Time.current, token_digest: nil)
      guest_return_links.delete_all
      guest_sessions.delete_all
    end
  end

  private
    def default_project_scope
      engagement_projects.build(project: project) if new_record? && project && engagement_projects.empty?
    end

    def valid_allocations
      rows = engagement_projects.reject(&:marked_for_destruction?)
      errors.add(:studio, "must match the project") if studio_id != project&.studio_id
      errors.add(:projects, "must include the starting project") unless rows.any? { |row| row.project_id == project_id }
      errors.add(:projects, "must contain at most 50 projects") if rows.size > 50
      if allocation_mode == "custom" && (agreed_amount.nil? || rows.any? { |row| row.allocated_amount.nil? } || rows.sum { |row| row.allocated_amount || 0 } != agreed_amount)
        errors.add(:base, "Custom allocations must add up to the agreed amount")
      end
      if persisted? && deliverables.where.not(project_id: rows.map(&:project_id)).exists?
        errors.add(:projects, "cannot be removed while their deliverables are shared; unshare them first")
      end
    end

    # @impl MONEY_TRACKING.lines
    def validate_agreement_money
      project.studio.lock! if new_record? && project
      errors.add(:currency, "must match the studio currency") if project && currency != project.studio.currency
      return unless persisted? && will_save_change_to_agreed_amount? && money_entry
      money_entry.lock!
      @previous_agreement = self.class.where(id: id).pick(:agreed_amount)
      if @previous_agreement.present?
        errors.add(:money_note, "is required (up to 500 characters)") unless money_note.present? && money_note.length <= 500
      end
      errors.add(:base, "A core member is required to change the agreement") unless money_actor || Current.user
      errors.add(:agreed_amount, "cannot be below settled money") if (agreed_amount || 0) < money_entry.paid
    end

    def record_agreement_money
      build_money_entry(project: project, person: person, phase: phase, title: role).save! unless money_entry
      if @allocation_before && @allocation_before != allocation_snapshot
        money_entry.money_changes.create!(user: money_actor || Current.user, note: "Project allocation updated", details: { allocations: [ @allocation_before.to_json, allocation_snapshot.to_json ] })
        @allocation_before = nil
      end
      if saved_change_to_agreed_amount?
        money_entry.money_changes.create!(user: money_actor || Current.user,
          note: money_note.presence || "Initial agreement",
          mention_references: mention_references.select { |ref| ref["field"] == "money_note" }.map { |ref| ref.merge("field" => "note") },
          details: { agreed_amount: [ (@previous_agreement || agreed_amount_before_last_save)&.to_s, agreed_amount&.to_s ] })
      end
    end

    def valid_scope_and_dates
      errors.add(:person, "must belong to this studio") if person && person.studio_id != project&.studio_id
      errors.add(:phase, "must belong to this project") if phase && phase.project_id != project_id
      %w[starts_on ends_on].each do |field|
        raw = public_send("#{field}_before_type_cast")
        next if raw.blank? || raw.is_a?(Date)
        errors.add(field, "must be a valid date") unless raw.to_s.match?(/\A\d{4}-\d{2}-\d{2}\z/) && Date.iso8601(raw)
      rescue Date::Error
        errors.add(field, "must be a valid date")
      end
      errors.add(:ends_on, "must be on or after start") if starts_on && ends_on && ends_on < starts_on
      raw_deadline = access_until_before_type_cast
      if raw_deadline.is_a?(String)
        begin
          DateTime.iso8601(raw_deadline)
        rescue Date::Error
          errors.add(:access_until, "must be a valid date and time")
        end
      end
      raw = agreed_amount_before_type_cast
      errors.add(:agreed_amount, "must have at most two decimal places") if raw.present? && !raw.to_s.match?(/\A\d+(\.\d{1,2})?\z/)
    end
end
