# @impl GUEST_COLLABORATION.sharing
class ProjectArtifactsController < ApplicationController
  include ProjectAccess
  include CollaborationActions

  def index
    @artifacts = @project.artifacts.with_attached_file.order(created_at: :desc, id: :desc)
  end

  def create
    with_artifacts do |artifacts|
      save_project_artifacts!(artifacts)
    end
    redirect_to(params[:return_to] == "project_home" ? studio_project_path(@studio, @project) : studio_project_artifacts_path(@studio, @project), notice: "Files and links added.")
  end

  def destroy
    artifact = public_find(@project.artifacts, :id)
    return if performed?
    artifact.with_lock { artifact.destroy! }
    redirect_to studio_project_artifacts_path(@studio, @project), notice: "Removed from project.", status: :see_other
  end
end
