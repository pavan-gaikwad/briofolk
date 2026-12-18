# @impl PROJECT_WORK.structure
class StudioTasksController < ApplicationController
  include StudioAccess
  include StudioTaskWorkspace

  def index
    load_studio_tasks
  end

  def create
    attributes, project_id = TaskQuickAdd.parse(params.expect(work_item: %i[title mention_references target_on visible_to_clients]), projects: @studio.projects.visible_to(Current.user), today: @studio.today, project_id: params[:project_id])
    if project_id.blank?
      load_studio_tasks(home: params[:return_to] == "studio")
      @task_error = "Choose a project with #project"
      return render :index, status: :unprocessable_entity
    end
    @project = Project.locate_public(@studio.projects.visible_to(Current.user), project_id)
    raise ActiveRecord::RecordNotFound unless @project
    @task = @project.tasks.new(attributes)
    @task.plan_actor = Current.user
    @project.with_lock do
      @task.position = (@project.tasks.maximum(:position) || -1) + 1
      @task.save!
      @project.touch
    end
    redirect_to(params[:return_to] == "studio" ? studio_path(@studio) : studio_tasks_path(@studio), status: :see_other)
  rescue ActiveRecord::RecordInvalid => error
    load_studio_tasks(home: params[:return_to] == "studio")
    @composer_project = @project
    @task_error = error.message
    render :index, status: :unprocessable_entity
  end
end
