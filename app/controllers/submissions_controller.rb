# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.audience
# @impl GUEST_COLLABORATION.review
class SubmissionsController < ApplicationController
  include ProjectAccess
  include CollaborationActions
  before_action { @deliverable = public_find(@project.deliverables, :deliverable_id) }

  def show
  end

  def create
    with_artifacts { |artifacts| @deliverable.submit!({ user: Current.user, body: params[:body], mention_references: params[:mention_references] || "[]" }, artifacts: artifacts) }
    redirect_to studio_project_submission_path(@studio, @project, @deliverable), notice: "Work submitted for review."
  end

  def review
    submission = @deliverable.submissions.find(params[:submission_id])
    @deliverable.review!(submission, user: Current.user, outcome: params[:outcome], body: params[:body], mention_references: params[:mention_references] || "[]")
    redirect_to studio_project_submission_path(@studio, @project, @deliverable), notice: "Review recorded."
  end
end
