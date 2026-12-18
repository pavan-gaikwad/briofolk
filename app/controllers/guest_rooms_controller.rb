# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.audience
# @impl GUEST_COLLABORATION.room
# @impl GUEST_COLLABORATION.review
# @impl GUEST_COLLABORATION.conversations
class GuestRoomsController < ApplicationController
  include GuestAccess
  include CollaborationActions

  def show
    @conversation = guest_conversation
    @assigned_tasks = @engagement.assigned_tasks
    @client_items_visible = @engagement.client_items_visible?
    return unless @client_items_visible
    @client_board_posts = @engagement.client_board_posts
    @client_board_comment_counts = Comment.where(commentable_type: "BoardPost", commentable_id: @client_board_posts.map(&:id)).group(:commentable_id).count
    @client_visible_tasks = @engagement.client_visible_tasks
    @client_subtask_summaries = Task.subtask_summaries_for(@client_visible_tasks)
    @client_visible_artifacts = @engagement.client_visible_artifacts
  end

  def board_post
    @post = public_find(@engagement.client_board_posts, :post_id)
    return if performed?
    load_board_thread
  end

  def board_post_comment
    @post = public_find(@engagement.client_board_posts, :post_id)
    add_client_comment!(@post)
    redirect_to board_post_guest_room_path(post_id: @post.to_param, anchor: "comment-#{@comment.id}"), notice: "Comment posted.", status: :see_other
  rescue ActiveRecord::RecordInvalid
    load_board_thread
    render :board_post, status: :unprocessable_entity
  end

  def task_comment
    task = public_find(@engagement.client_visible_tasks, :task_id)
    add_client_comment!(task)
    redirect_to guest_room_path(anchor: "shared-task-#{task.to_param}"), notice: "Comment posted.", status: :see_other
  rescue ActiveRecord::RecordInvalid
    @failed_task_id = task.id
    show
    render :show, status: :unprocessable_entity
  end

  private def load_board_thread
    @comments = @post.comments.includes(:user, engagement: :person).order(:created_at, :id)
    @artifacts = @post.artifacts.with_attached_file.order(:created_at, :id)
    @comment ||= @post.comments.new(project: @post.project)
  end

  private def add_client_comment!(subject)
    # GuestAccess holds studio and engagement locks for the duration of this write.
    subject.with_lock do
      raise ActiveRecord::RecordNotFound unless @engagement.client_items_visible? && subject.visible_to_clients? && !subject.try(:deleted_at?)
      @comment = subject.comments.new(params.expect(comment: [ :body, :mention_references ]))
      @comment.assign_attributes(project: subject.project, engagement: @engagement)
      @comment.save!
    end
  end

  # @impl GUEST_COLLABORATION.assigned_tasks
  def task
    assigned = @engagement.assigned_tasks
    task = public_find(assigned, :task_id)
    status = params[:status]
    return head :unprocessable_entity unless %w[todo done].include?(status)

    project = task.project
    project.with_lock do
      task = assigned.find(task.id)
      if params[:lock_version].present? && task.lock_version.to_s != params[:lock_version].to_s
        return head :conflict
      end
      task.update!(status: status)
      project.touch
    end
    redirect_to guest_room_path(anchor: "guest-tasks"), notice: status == "done" ? "Task completed." : "Task reopened."
  rescue ActiveRecord::StaleObjectError
    head :conflict
  end

  # @impl REPEAT_COLLABORATION.notifications
  def notifications
    raise ActiveRecord::RecordNotFound if params[:engagement_id].present? && params[:engagement_id].to_s != @engagement.id.to_s
    @recipient = @engagement
    @inbox = Notification.for_guest(@engagement)
    @mentions = request.path.end_with?("/mentions")
    @inbox = @mentions ? @inbox.mentions : @inbox.fyi
    @inbox_path = @mentions ? mentions_guest_room_path : notifications_guest_room_path
    @preferences_path = preferences_guest_room_path
    render "notifications/index"
  end

  def notification
    notification = Notification.for_guest(@engagement).find(params[:notification_id])
    notification.update!(read_at: notification.read_at || Time.current)
    redirect_to notification.destination
  end

  def read_all_notifications
    inbox = Notification.for_guest(@engagement)
    mentions = params[:scope] == "mentions"
    (mentions ? inbox.mentions : inbox.fyi).unread.update_all(read_at: Time.current)
    redirect_to (mentions ? mentions_guest_room_path : notifications_guest_room_path), notice: "All caught up.", status: :see_other
  end

  def preferences
    value = params[:email_notifications]
    return head :unprocessable_entity unless %w[0 1].include?(value)
    @engagement.update!(email_notifications: value == "1")
    redirect_to notifications_guest_room_path, notice: "Email preference saved."
  end

  def messages
    render_chat_updates(guest_conversation)
  end

  def message
    message = post_message(guest_conversation, engagement: @engagement)
    return render_chat_reply(message) if request.format.json?
    redirect_to guest_room_path(chat_project_id: params[:chat_project_id]), notice: "Message added."
  end

  def submit
    raise ActiveRecord::RecordNotFound unless @engagement.kind == "collaborator"
    deliverable = @engagement.deliverables.find(params[:deliverable_id])
    with_artifacts { |artifacts| deliverable.submit!({ engagement: @engagement, body: params[:body], mention_references: params[:mention_references] || "[]" }, artifacts: artifacts) }
    redirect_to guest_room_path, notice: "Work submitted for review."
  end

  def review
    raise ActiveRecord::RecordNotFound unless @engagement.kind == "client"
    deliverable = @engagement.deliverables.find(params[:deliverable_id])
    submission = deliverable.submissions.find(params[:submission_id])
    deliverable.review!(submission, engagement: @engagement, outcome: params[:outcome], body: params[:body], mention_references: params[:mention_references] || "[]")
    redirect_to guest_room_path, notice: "Review recorded."
  end

  private def guest_conversation
    return @engagement.conversation if params[:chat_project_id].blank?
    Conversation.group_for(@engagement.projects.find(params[:chat_project_id]))
  end

  def destroy
    @guest_session.destroy!
    cookies.delete(:guest_session_id)
    redirect_to new_guest_return_path, notice: "You have signed out. Request an email link whenever you want to return."
  end
end
