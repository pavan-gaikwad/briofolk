# @impl PROJECT_WORK.board
class BoardPostsController < ApplicationController
  include ProjectAccess
  include CollaborationActions

  before_action :set_post, only: %i[show comment]
  before_action :set_editable_post, only: %i[edit update destroy pin attach detach]

  rescue_from ActiveRecord::StaleObjectError do
    @post.reload
    @post.errors.add(:base, "Someone changed this post. Review the latest version before trying again.")
    render :edit, status: :conflict
  end

  def index
    @posts = @project.board_posts.ordered.includes(:user, :artifacts, :comments)
    @posts = @posts.where(category: params[:category]) if params[:category].present?
  end

  def show
    @comments = @post.comments.includes(:user, engagement: :person).order(:created_at, :id)
    @artifacts = @post.artifacts.with_attached_file.order(:id)
    @comment ||= @post.comments.new(project: @project)
  end

  def new
    @post = @project.board_posts.new
  end

  def create
    @post = @project.board_posts.new(post_params.except(:lock_version).merge(user: Current.user))
    with_artifacts do |artifacts|
      @post.artifacts = artifacts
      @post.save!
    end
    redirect_to [ @studio, @project, @post ], status: :see_other
  rescue ActiveRecord::RecordInvalid, Artifact::Invalid => error
    @post.errors.add(:base, error.message) if @post.errors.empty?
    render :new, status: :unprocessable_entity
  end

  def edit
  end

  def update
    # The model rejects a changed visibility, including a forged form submission.
    if @post.update(post_params)
      redirect_to [ @studio, @project, @post ], status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    modify_post { @post.destroy! }
    redirect_to studio_project_board_posts_path(@studio, @project), status: :see_other
  end

  def pin
    modify_post { @post.update!(pinned_at: @post.pinned? ? nil : Time.current) }
    redirect_to [ @studio, @project, @post ], status: :see_other
  end

  def attach
    with_artifacts do |artifacts|
      modify_post do
        raise Artifact::Invalid, "Choose a file or an HTTPS link" if artifacts.empty?
        raise Artifact::Invalid, "Include up to #{Artifact::MAX_ATTACHMENTS} files or links" if @post.artifacts.count + artifacts.size > Artifact::MAX_ATTACHMENTS
        @post.artifacts.concat(artifacts)
        @post.touch
      end
    end
    redirect_to [ @studio, @project, @post ], status: :see_other
  end

  def detach
    modify_post do
      artifact = Artifact.locate_public(@post.artifacts, params[:artifact_id]) || raise(ActiveRecord::RecordNotFound)
      artifact.destroy!
      @post.touch
    end
    redirect_to [ @studio, @project, @post ], status: :see_other
  end

  def comment
    with_post_lock do
      @comment = @post.comments.new(params.expect(comment: [ :body, :mention_references ]))
      @comment.assign_attributes(user: Current.user, project: @project)
      @comment.save!
      @post.touch
      @project.touch
    end
    redirect_to studio_project_board_post_path(@studio, @project, @post, anchor: "comment-#{@comment.id}"), status: :see_other
  rescue ActiveRecord::RecordInvalid
    show
    render :show, status: :unprocessable_entity
  end

  private
    def post_params
      params.expect(board_post: [ :title, :body, :category, :mention_references, :visible_to_clients, :lock_version ])
    end

    def set_post
      @post = public_find(@project.board_posts, :id)
    end

    def set_editable_post
      @post = public_find(@project.board_posts, :id) do |record|
        raise ActiveRecord::RecordNotFound unless record.editable_by?(Current.user)
      end
    end

    # Mention validation takes the studio lock. Acquire it before the post, as edits do.
    def with_post_lock(&block)
      @studio.with_lock { @post.with_lock(&block) }
    end

    def modify_post
      with_post_lock do
        if params.key?(:lock_version) && params[:lock_version].to_s != @post.lock_version.to_s
          raise ActiveRecord::StaleObjectError.new(@post, action_name)
        end
        yield
      end
    end
end
