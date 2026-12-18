# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.audience
# @impl PROJECT_WORK.templates
# @impl PROJECT_WORK.mission
# @impl PROJECT_WORK.hierarchy
# @impl PROJECT_WORK.home
# @impl STUDIO_CLIENTS.project
# @impl PRIVATE_PROJECTS.create
# @impl PRIVATE_PROJECTS.access
class ProjectsController < ApplicationController
  include ProjectAccess
  skip_before_action :set_project, only: %i[index new create]

  # @impl STUDIO_FOUNDATION.shell
  def index
    @projects = @studio.projects.visible_to(Current.user).includes(:client, :children)
    @preferences = ProjectPreference.where(user: Current.user, project_id: @projects.map(&:id)).index_by(&:project_id)
    @ordered_projects = @projects.sort_by { |project| [ @preferences[project.id]&.last_accessed_at || project.updated_at, project.id ] }.reverse
    @projects_view = %w[active favorites all].include?(params[:projects_view]) ? params[:projects_view] : "active"
    @project_query = params[:project_query].to_s.strip.first(140)
    open_tasks = Task.unfinished.where(project_id: @projects.map(&:id)).includes(:assignee).group_by(&:project_id)
    @project_task_counts = @projects.to_h do |project|
      rows = open_tasks.fetch(project.id, [])
      [ project.id, [ rows.count { |task| task.assignee&.user_id == Current.user.id }, rows.size ] ]
    end
  end

  def new
    @templates = Template.available_to(@studio).in_order_of(:category, [ "Agency" ], filter: false).order(:id)
    @template = @templates.find(params[:template_id]) if params[:template_id].present?
    @project = @studio.projects.new(parent: selected_parent(params[:parent_id]), template: @template)
    @project.icon ||= @project.icon_name if @template
    @phase_input = @project.phases.new(title: @phase_names)
    @phase_names = @template.structure["phases"].join("\n") if @template&.valid?
    @phase_input.title = @phase_names
  end

  # @impl REUSABLE_WORK.nesting
  def create
    @template = Template.available_to(@studio).find(params[:template_id])
    @phase_names = params[:phase_names]
    @phase_input = Phase.new(project: @studio.projects.new, title: @phase_names, mention_references: params[:phase_mentions] || "[]")
    @project = @template.instantiate(studio: @studio, attributes: project_attributes,
      phase_names: @phase_names, actor: Current.user, children: project_children, phase_mentions: params[:phase_mentions], child_mentions: child_mention_inputs)
    if @project.persisted?
      redirect_to [ @studio, @project ], notice: "Project created."
    else
      render :new, status: :unprocessable_entity
    end
  rescue ArgumentError => error
    @project = @studio.projects.new(project_attributes)
    @project.errors.add(:base, error.message)
    render :new, status: :unprocessable_entity
  end

  def show
    @activities = StudioActivity.for(@studio, project: @project, visible_to: Current.user)
    @tasks = @project.home_tasks
    @overdue = @project.home_overdue(@studio.today)
  end

  # @impl STUDIO_FOUNDATION.shell
  def favorite
    preference = ProjectPreference.create_or_find_by!(user: Current.user, project: @project)
    preference.with_lock { preference.update!(favorited: !preference.favorited) }
    respond_to do |format|
      format.json { render json: { favorited: preference.favorited } }
      format.html { redirect_back fallback_location: studio_path(@studio), notice: preference.favorited ? "Project favorited." : "Removed from favorites.", status: :see_other }
    end
  end

  def work
  end

  def edit
  end

  def update
    if @project.update(project_attributes)
      redirect_to [ @studio, @project ], notice: "Project updated."
    else
      render :edit, status: :unprocessable_entity
    end
  rescue ActiveRecord::StaleObjectError
    @project.errors.add(:base, "Someone updated this project. Reload the page before saving again.")
    render :edit, status: :unprocessable_entity
  end

  # @impl PROJECT_WORK.layout
  def layout
    value = params[:layout].respond_to?(:to_unsafe_h) ? params[:layout].to_unsafe_h : params[:layout]
    @studio.with_lock do
      @project.with_lock do
        context = @project.context.except("layout")
        context["layout"] = value unless params[:reset] == "true"
        @project.update!(context: context)
      end
    end
    respond_to do |format|
      format.json { render json: { layout: @project.layout } }
      format.html { redirect_to [ @studio, @project ], status: :see_other }
    end
  rescue ActiveRecord::RecordInvalid
    render json: { error: "Invalid project layout" }, status: :unprocessable_entity
  end

  def criterion
    @project.with_lock do
      item = @project.done_when.find { |entry| entry["id"] == params[:criterion_id] }
      raise ActiveRecord::RecordNotFound unless item
      raise ActionController::BadRequest unless %w[0 1].include?(params[:done])
      item["done"] = params[:done] == "1"
      @project.save!
    end
    redirect_to [ @studio, @project ]
  end

  private
    def child_mention_inputs
      return {} unless params[:children].respond_to?(:values)
      TemplateRecipes.rows(params[:children]).each_with_index.to_h do |row, index|
        [ index, { title: row[:title], references: row[:mention_references] } ]
      end
    end

    def project_children
      return [] if params.key?(:subprojects) && params[:subprojects] != "yes"
      return TemplateRecipes.parse(params[:children], studio: @studio) if params[:subprojects] == "yes" || params.key?(:children)
      nil
    end

    def project_attributes
      attributes = params.expect(project: [ :mention_references, :icon, :title, :mission, :target_on, :status, :done_when_text, :budget_amount, :parent_id, :client_id, :lock_version, :tags_text, :release_managed_by_parent, :visibility, :private, member_ids: [] ]).to_h
      private_choice = attributes.delete(:private)
      member_ids = attributes.delete(:member_ids)
      attributes[:status] = "active" if action_name == "create"
      if action_name == "create"
        attributes[:visibility] = private_choice.to_s == "true" ? "private" : "studio"
        attributes[:invited_member_ids] = member_ids
      elsif !params[:project].key?(:visibility)
        attributes.delete(:visibility)
      end
      attributes[:parent] = selected_parent(attributes.delete(:parent_id)) if attributes.key?(:parent_id)
      attributes[:client] = selected_client(attributes.delete(:client_id)) if attributes.key?(:client_id)
      if @project&.persisted? && params[:field_values].respond_to?(:permit)
        values = params[:field_values].permit(*@project.context.fetch("fields", [])).to_h
        attributes[:context] = @project.context.merge("values" => values)
        attributes[:context]["icon"] = attributes.delete(:icon).presence if attributes.key?(:icon)
      end
      attributes
    end

    def selected_parent(id)
      @studio.projects.visible_to(Current.user).find(id) if id.present?
    end

    def selected_client(id)
      @studio.clients.find(id) if id.present?
    end
end
