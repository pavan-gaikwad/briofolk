# @impl PRIVATE_PROJECTS.access
class ProjectMembershipsController < ApplicationController
  include ProjectAccess

  def create
    raise ActiveRecord::RecordNotFound unless @project.private?
    user_id = params[:user_id].to_s
    raise ActiveRecord::RecordNotFound if user_id.blank?
    user = @studio.memberships.find_by(user_id: user_id)&.user
    raise ActiveRecord::RecordNotFound unless user
    @project.project_memberships.find_or_create_by!(user: user)
    redirect_to [ @studio, @project ], notice: "Member invited."
  end

  def destroy
    membership = public_find(@project.project_memberships, :id)
    return if performed?
    if @project.project_memberships.count <= 1
      flash.now[:alert] = "A private project keeps at least one member."
      @activities = StudioActivity.for(@studio, project: @project, visible_to: Current.user)
      @tasks = @project.home_tasks
      @overdue = @project.home_overdue(@studio.today)
      lookup_context.prefixes.unshift("projects")
      return render template: "projects/show", status: :unprocessable_entity
    end
    membership.destroy!
    redirect_to [ @studio, @project ], notice: "Member removed."
  end
end
