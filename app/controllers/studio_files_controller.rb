# @impl GUEST_COLLABORATION.sharing
# @impl PRIVATE_PROJECTS.access
class StudioFilesController < ApplicationController
  include StudioAccess
  include CollaborationActions

  def index
    load_studio_files
  end

  def create
    @project = Project.locate_public(@studio.projects.visible_to(Current.user), params[:project_id].to_s)
    raise ActiveRecord::RecordNotFound unless @project
    with_artifacts do |artifacts|
      save_project_artifacts!(artifacts)
      @project.touch
    end
    redirect_to studio_files_path(@studio, project_id: params[:return_project_id].presence), notice: "Added to #{@project.title}.", status: :see_other
  end

  private
    def load_studio_files
      @projects = @studio.projects.visible_to(Current.user).order(:title)
      @selected_project = Project.locate_public(@projects, params[:project_id].to_s) if params[:project_id].present?
      @upload_project = @selected_project || @studio.projects.visible_to(Current.user).order(updated_at: :desc, id: :desc).first
      @filter = %w[all files links].include?(params[:filter]) ? params[:filter] : "all"
      @query = params[:q].to_s.strip.first(140)
      owner_ids = @selected_project ? [ @selected_project.id ] : @projects.select(:id)
      scope = Artifact.where(owner_type: "Project", owner_id: owner_ids).with_attached_file.includes(:owner).order(created_at: :desc, id: :desc)
      scope = scope.joins(:file_attachment) if @filter == "files"
      scope = scope.where.not(url: [ nil, "" ]) if @filter == "links"
      @artifacts = scope.limit(200).to_a
      if @query.present?
        needle = @query.downcase
        @artifacts.select! { |artifact| [ artifact.label, artifact.project.title ].join(" ").downcase.include?(needle) }
      end
      @comment_counts = Comment.where(commentable_type: "Artifact", commentable_id: @artifacts.map(&:id)).group(:commentable_id).count
    end
end
