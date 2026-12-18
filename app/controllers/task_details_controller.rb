# @impl COLLABORATIVE_MENTIONS.identity
# @impl PROJECT_WORK.structure
class TaskDetailsController < ApplicationController
  include ProjectAccess
  include CollaborationActions
  before_action { @task = public_find(@project.tasks, :id) }

  rescue_from ActiveRecord::RecordInvalid, Artifact::Invalid, ActiveRecord::StaleObjectError do |error|
    @error_message = error.is_a?(ActiveRecord::StaleObjectError) ? "This task changed in another session. Close and reopen it before saving." : error.message
    if params[:popover] == "1"
      comments_popover
    else
      render :show, status: :unprocessable_entity
    end
  end
  rescue_from IOError, SystemCallError do
    @error_message = "The file could not be stored. Please select it and try again."
    render :show, status: :unprocessable_entity
  end

  def show
    TaskRead.mark_read!(user: Current.user, task: @task)
  end

  def comments_popover
    @previous_read_at = TaskRead.find_by(user: Current.user, task: @task)&.last_read_at
    read_time = Time.current
    @recent_comments = @task.comments.includes(:user, engagement: :person).order(created_at: :desc, id: :desc).limit(5).to_a.reverse
    @total_comments = @task.comments.count
    TaskRead.mark_read!(user: Current.user, task: @task, time: read_time)
    @comment ||= @task.comments.new(project: @project, user: Current.user)
    render partial: "task_details/comments_popover", status: @comment.errors.any? ? :unprocessable_entity : :ok
  end

  def update
    @task.assign_attributes(params.expect(task: %i[title description mention_references status phase_id assignee_id target_on lock_version]))
    @task.plan_actor = Current.user
    @project.with_lock do
      @task.save!
      @project.touch
    end
    saved("Task saved.")
  end

  def comment
    @comment = @task.comments.new(params.expect(comment: [ :body, :mention_references ]))
    @comment.assign_attributes(project: @project, user: Current.user)
    @studio.with_lock { @task.with_lock { @comment.save! } }
    TaskRead.mark_read!(user: Current.user, task: @task)
    @comment = nil
    return comments_popover if params[:popover] == "1"
    saved("Comment posted.")
  end

  def attach
    with_artifacts do |artifacts|
      raise Artifact::Invalid, "Choose a file or an HTTPS link" if artifacts.empty?
      @task.with_lock do
        artifacts.each { |artifact| artifact.owner = @task; artifact.save! }
      end
    end
    saved("Files and links attached.")
  end

  def detach
    artifact = public_find(@task.artifacts, :artifact_id)
    return if performed?
    artifact.with_lock { artifact.destroy! }
    saved("Attachment removed.")
  end

  private
    def saved(message)
      @saved_message = message
      if turbo_frame_request?
        render :show
      else
        redirect_to studio_project_task_path(@studio, @project, @task, return_to: params[:return_to]), notice: message, status: :see_other
      end
    end
end
