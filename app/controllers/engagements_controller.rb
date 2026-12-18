# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.audience
# @impl GUEST_COLLABORATION.engagements
# @impl STUDIO_CLIENTS.people
# @impl STUDIO_CLIENTS.ui
# @impl GUEST_COLLABORATION.access
# @impl GUEST_COLLABORATION.sharing
# @impl GUEST_COLLABORATION.room
class EngagementsController < ApplicationController
  include ProjectAccess
  include CollaborationActions
  before_action :set_engagement, except: %i[index new create]

  def index
    @engagements = @project.shared_engagements.includes(:person).order(:created_at)
  end

  def new
    @engagement = @project.engagements.new(access_until: 30.days.from_now, currency: @studio.currency)
    @person = Person.new
    @people = @studio.people.order(Arel.sql("CASE WHEN client_id = ? THEN 0 ELSE 1 END", @project.client_id), :name)
  end

  def create
    @engagement = @project.engagements.new(engagement_attributes.reverse_merge(currency: @studio.currency))
    @engagement.phase = @project.phases.find(params[:phase_id]) if params[:phase_id].present?
    @person = params[:person_id].present? ? @studio.people.find(params[:person_id]) : @studio.people.find_or_initialize_by(email_address: params[:email_address].to_s.strip.downcase)
    @person.name = params[:name] if @person.new_record?
    Engagement.transaction do
      @person.save!
      @engagement.person = @person
      configure_scope
      @engagement.save!
    end
    redirect_to [ @studio, @project, @engagement ], notice: "Engagement created. Select what to share, then invite your guest."
  rescue ActiveRecord::RecordInvalid
    @people = @studio.people.order(Arel.sql("CASE WHEN client_id = ? THEN 0 ELSE 1 END", @project.client_id), :name)
    render :new, status: :unprocessable_entity
  end

  def show
  end

  def edit
  end

  def update
    attributes = engagement_attributes.except(:kind)
    @engagement.money_actor = Current.user
    saved = @engagement.with_access_write_lock do
      @engagement.assign_attributes(attributes)
      configure_scope
      @engagement.save
    end
    if saved
      redirect_to [ @studio, @project, @engagement ], notice: "Engagement updated."
    else
      render :edit, status: :unprocessable_entity
    end
  rescue ActiveRecord::StaleObjectError
    @engagement.errors.add(:base, "This engagement changed. Reload before saving again.")
    render :edit, status: :conflict
  end

  def invite
    token = @engagement.issue!
    GuestMailer.invitation(@engagement, token).deliver_now
    notice = Rails.env.production? ? "Invitation sent to #{@engagement.person.email_address}." : "Invitation prepared. In development, open its email in tmp/mail."
    redirect_to [ @studio, @project, @engagement ], notice: notice
  end

  def close
    @engagement.close!
    redirect_to [ @studio, @project, @engagement ], notice: "Guest access closed. The work and conversation are preserved."
  end

  def share
    ids = Array(params[:deliverable_ids]).reject(&:blank?).map(&:to_s).uniq
    @engagement.with_lock do
      work = Deliverable.where(project_id: @engagement.project_ids, id: ids)
      raise ActiveRecord::RecordNotFound unless work.size == ids.size
      @engagement.deliverables = work
    end
    redirect_to [ @studio, @project, @engagement ], notice: "Shared work updated."
  end

  def reference
    with_artifacts do |artifacts|
      raise Artifact::Invalid, "Choose one reference file or link" unless artifacts.size == 1
      artifacts.each { |artifact| artifact.owner = @engagement; artifact.save! }
    end
    redirect_to [ @studio, @project, @engagement ], notice: "Reference shared."
  end

  private
    def set_engagement
      @engagement = public_find(@studio.engagements, :id)
      raise ActiveRecord::RecordNotFound unless @engagement.project_id == @project.id || @engagement.project_ids.include?(@project.id)
    end

    def configure_scope
      return unless params.key?(:engagement_scope)
      input = params.expect(engagement_scope: [ :mode, project_ids: [], amounts: {} ])
      @engagement.studio ||= @studio
      @engagement.configure_projects(ids: input[:project_ids], mode: input[:mode], amounts: input[:amounts] || {})
    end

    def engagement_attributes
      params.expect(engagement: %i[mention_references role kind brief terms session_details starts_on ends_on agreed_amount currency access_until money_note lock_version])
    end
end
