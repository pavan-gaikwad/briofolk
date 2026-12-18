# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.audience
# @impl PROJECT_WORK.structure
# @impl PROJECT_WORK.history
class WorkItemsController < ApplicationController
  include ProjectAccess
  before_action :set_kind
  before_action :set_item, only: %i[edit update move destroy]

  def new
    @item = @project.public_send(@kind).new
  end

  def create
    attributes = item_attributes
    attributes, = TaskQuickAdd.parse(attributes, projects: [], today: @studio.today) if @kind == "tasks"
    @item = @project.public_send(@kind).new(attributes)
    save_item
  end

  def edit
    load_relations
  end

  def update
    @item.assign_attributes(item_attributes)
    save_item
  rescue ActiveRecord::StaleObjectError
    return render json: { error: "This work changed in another session. Reload before editing again." }, status: :conflict if request.format.json?
    @item.errors.add(:base, "Someone updated this work. Reload the page before saving again.")
    load_relations
    render :edit, status: :unprocessable_entity
  end

  def move
    raise ActiveRecord::RecordNotFound unless @item.is_a?(Task)
    phase = @project.phases.find(params[:phase_id]) if params[:phase_id].present?
    @item.move_to!(phase: phase, before_id: params[:before_id], version: params.require(:lock_version))
    render_editor
  rescue ActiveRecord::StaleObjectError
    render json: { error: "This task changed in another session. Reload before moving it again." }, status: :conflict
  end

  def destroy
    raise ActiveRecord::RecordNotFound unless @item.is_a?(Task)
    @project.with_lock { @item.update!(deleted_at: Time.current); @project.touch }
    unless request.format.json?
      flash[:undo_task_id] = @item.id
      flash[:undo_return_to] = params[:return_to]
    end
    request.format.json? ? render_editor : redirect_to(work_return_path, status: :see_other)
  end

  def restore
    raise ActiveRecord::RecordNotFound unless @kind == "tasks"
    @item = public_find(@project.tasks.unscope(where: :deleted_at).where.not(deleted_at: nil), :id)
    @project.with_lock { @item.update!(deleted_at: nil); @project.touch }
    request.format.json? ? render_editor : redirect_to(work_return_path, status: :see_other)
  end

  private
    def work_return_path
      case params[:return_to]
      when "studio" then studio_path(@studio)
      when "tasks" then studio_tasks_path(@studio)
      when "home" then studio_project_path(@studio, @project)
      else work_studio_project_path(@studio, @project)
      end
    end

    # @impl STUDIO_NOW.impact
    def load_relations
      visible_ids = @studio.projects.visible_to(Current.user).pluck(:id)
      @dependencies = WorkDependency.where(studio: @studio, dependent: @item).includes(:prerequisite, :user, :removed_by).order(:id).select { |edge| visible_ids.include?(edge.prerequisite.project_id) }
      @outgoing = WorkDependency.active.where(studio: @studio, prerequisite: @item).includes(dependent: :project).select { |edge| visible_ids.include?(edge.dependent.project_id) }
      @work_choices = WorkDependency.work_in(@studio).select { |item| item != @item && visible_ids.include?(item.project_id) }.sort_by { |item| [ item.project.title, item.title ] }
      @impact_notes = ImpactNote.where(project: @project, subject: @item).includes(:user).order(created_at: :desc)
      phase = @item.is_a?(Phase) ? @item : @item.phase
      @linked_engagements = phase ? @project.engagements.where(phase: phase).includes(:person) : []
      @linked_money = phase ? @project.money_entries.where(phase: phase).includes(:engagement, :settlements) : []
    end

    def set_kind
      @kind = params[:kind]
      raise ActiveRecord::RecordNotFound unless %w[phases milestones deliverables tasks].include?(@kind)
    end

    def set_item
      @item = public_find(@project.public_send(@kind), :id)
    end

    def item_attributes
      fields = %i[title target_on lock_version mention_references]
      fields += @kind == "phases" ? %i[starts_on status position] : [ :phase_id ]
      fields << :actual_on if @kind == "milestones"
      fields += %i[status assignee_id description mention_references] if @kind == "tasks"
      fields << :visible_to_clients if @kind == "tasks" && action_name == "create"
      attributes = params.expect(work_item: fields)
      if attributes[:phase_id].present?
        attributes[:phase] = @project.phases.find(attributes.delete(:phase_id))
      end
      attributes
    end

    def save_item
      @item.plan_actor = Current.user
      saved = @project.with_lock do
        @item.position = (@project.tasks.maximum(:position) || -1) + 1 if @item.is_a?(Task) && @item.new_record?
        @item.position = (@project.phases.maximum(:position) || -1) + 1 if @item.is_a?(Phase) && @item.new_record? && !params[:work_item].key?(:position)
        @item.save.tap { |success| @project.touch if success }
      end
      if saved
        request.format.json? ? render_editor : redirect_to(work_return_path, notice: "Work saved.")
      elsif request.format.json?
        render json: { error: @item.errors.full_messages.to_sentence }, status: :unprocessable_entity
      else
        load_relations if @item.persisted?
        render @item.new_record? ? :new : :edit, status: :unprocessable_entity
      end
    end

    def render_editor
      @project.reload
      render json: { html: render_to_string(partial: "projects/work_editor", formats: [ :html ]) }
    end
end
