# @impl PM_ASSISTANT.scope
class PmAssistantThreadsController < ApplicationController
  include PmAssistantAccess
  before_action :load_thread, only: %i[show destroy]

  def index
    threads = personal_threads.select(:public_id, :title, :last_active_at).order(last_active_at: :desc, id: :desc).limit(10)
    render json: { threads: threads.as_json(except: :id), usage: usage }
  end

  def create
    project = public_find(@studio.projects.visible_to(Current.user), :project_id) if params[:project_id].present?
    @thread = personal_threads.create!(project: project)
    render json: thread_json, status: :created
  end

  def show
    render json: thread_json.merge(usage: usage)
  end

  def destroy
    @studio.with_lock do
      return head :conflict if @thread.pm_assistant_runs.exists?(status: "running")
      @thread.destroy!
    end
    head :no_content
  end
end
