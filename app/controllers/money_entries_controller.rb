# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.audience
# @impl MONEY_TRACKING.lines
# @impl MONEY_TRACKING.settlements
# @impl MONEY_TRACKING.rollups
# @impl MONEY_TRACKING.ui
class MoneyEntriesController < ApplicationController
  include ProjectAccess
  include CollaborationActions
  before_action :set_entry, except: %i[index new create]

  def index
    @scope = params[:scope].presence || "direct"
    raise Artifact::Invalid, "Choose a valid project scope" unless %w[direct contained].include?(@scope)
    visible_ids = @studio.projects.visible_to(Current.user).pluck(:id)
    ids = @project.money_scope_ids(include_children: @scope == "contained")
    ids &= visible_ids
    @money_project_ids = ids
    relation = MoneyEntry.for_projects(ids).where(project_id: visible_ids).includes(:project, :phase, :person, :engagement, :settlements)
    # ponytail: one project's financial lines in memory; paginate/aggregate in SQL if portfolios reach thousands of lines.
    @entries = relation.order(:created_at, :id).to_a
    @unallocated_count = @entries.count { |entry| entry.engagement&.allocation_mode == "unallocated" }
    @totals = MoneyOverview.new(@entries, project_ids: ids).totals
    @direct_totals = MoneyOverview.new(@entries, project_ids: [ @project.id ]).totals
    @phases = Phase.where(project_id: ids).order(:title)
    @engagements = Engagement.for_projects(ids).order(:role)
    @people = @studio.people.order(:name)
    { phase_id: @phases, engagement_id: @engagements, person_id: @people }.each do |field, records|
      if params[field].present?
        record = records.find(params[field])
        @entries = @entries.select { |entry| entry.public_send(field) == record.id }
      end
    end
    if params[:direction].present?
      raise Artifact::Invalid, "Choose cost or income" unless %w[cost income].include?(params[:direction])
      @entries = @entries.select { |entry| entry.direction == params[:direction] }
    end
    if params[:state].present?
      raise Artifact::Invalid, "Choose a valid money state" unless %w[unpriced planned committed partial settled due].include?(params[:state])
      @entries = @entries.select { |entry| params[:state] == "due" ? entry.due? : entry.state == params[:state] }
    end
  end

  def new
    @entry = @project.money_entries.new
  end

  def create
    @entry = @project.money_entries.new(entry_attributes)
    @entry.actor = Current.user
    if @entry.save
      redirect_to [ @studio, @project, @entry ], notice: "Money record added."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def show
  end

  def edit
  end

  def update
    @entry.actor = Current.user
    if @entry.update(entry_attributes)
      redirect_to [ @studio, @project, @entry ], notice: "Money record updated; previous values retained."
    else
      render :edit, status: :unprocessable_entity
    end
  rescue ActiveRecord::StaleObjectError
    @entry.errors.add(:base, "Someone updated this record. Reload before saving again.")
    render :edit, status: :unprocessable_entity
  end

  def settle
    @entry.settle!(params.expect(settlement: %i[amount occurred_on reference request_key mention_references]).to_h.symbolize_keys, actor: Current.user)
    redirect_to [ @studio, @project, @entry ], notice: "Settlement recorded."
  end

  def reverse
    settlement = @entry.settlements.find(params[:settlement_id])
    @entry.reverse!(settlement, actor: Current.user, reason: params[:reason], mention_references: params[:mention_references])
    redirect_to [ @studio, @project, @entry ], notice: "Settlement reversed. The original record is retained."
  end

  private
    def set_entry
      @entry = public_find(@project.money_entries, :id)
    end

    def entry_attributes
      attributes = params.expect(money_entry: %i[mention_references title direction planned_amount committed_amount due_on phase_id person_id change_note lock_version])
      if @entry&.persisted?
        %i[direction phase_id person_id].each do |field|
          if attributes.key?(field) && attributes[field].to_s != @entry.public_send(field).to_s
            raise Artifact::Invalid, "A money record's type and links cannot be reassigned"
          end
          attributes.delete(field)
        end
      else
        attributes[:phase] = @project.phases.find(attributes.delete(:phase_id)) if attributes[:phase_id].present?
        attributes[:person] = @studio.people.find(attributes.delete(:person_id)) if attributes[:person_id].present?
      end
      attributes
    end
end
