# @impl COLLABORATIVE_MENTIONS.identity
# @impl GUEST_COLLABORATION.conversations
class CommentsController < ApplicationController
  include ProjectAccess
  before_action :set_subject

  def index
    TaskRead.mark_read!(user: Current.user, task: @subject) if @subject.is_a?(Task)
    @comment = @subject.comments.new(project: @project)
  end

  def create
    @comment = @subject.comments.new(params.expect(comment: [ :body, :mention_references ]))
    @comment.project = @project
    @comment.user = Current.user
    # Serialize with removal so comments cannot outlive a concurrently deleted file.
    @studio.with_lock { @subject.with_lock { @comment.save! } }
    TaskRead.mark_read!(user: Current.user, task: @subject) if @subject.is_a?(Task)
    redirect_to studio_project_comments_path(@studio, @project, **@subject_params, anchor: "comment-#{@comment.id}"), status: :see_other
  rescue ActiveRecord::RecordInvalid
    render :index, status: :unprocessable_entity
  end

  private
    def set_subject
      raise ActiveRecord::RecordNotFound unless params[:task_id].present? ^ params[:artifact_id].present?
      if params[:task_id].present?
        @subject = public_find(@project.tasks, :task_id)
        return if performed?
        @subject_params = { task_id: @subject.to_param }
      else
        @subject = public_find(@project.artifacts.with_attached_file, :artifact_id)
        return if performed?
        @subject_params = { artifact_id: @subject.to_param }
      end
      @comments = @subject.comments.includes(:user, engagement: :person).order(:created_at, :id)
    end
end
