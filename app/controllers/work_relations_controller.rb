# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.audience
# @impl STUDIO_NOW.dependencies
# @impl STUDIO_NOW.impact
class WorkRelationsController < ApplicationController
  include ProjectAccess
  include CollaborationActions
  before_action :set_work

  def create
    kind, id = params[:prerequisite].to_s.split(":", 2)
    klass = WorkDependency::KINDS[kind]
    raise ActiveRecord::RecordNotFound unless klass && id.to_s.match?(/\A\d+\z/)
    prerequisite = klass.joins(:project).where(project_id: @studio.projects.visible_to(Current.user).select(:id)).find(id)
    WorkDependency.create!(studio: @studio, prerequisite: prerequisite, dependent: @item, user: Current.user, explanation: params[:explanation], mention_references: params[:mention_references] || "[]")
    return_to_work("Dependency added.")
  end

  def destroy
    dependency = public_find(WorkDependency.where(studio: @studio, dependent: @item), :dependency_id)
    return if performed?
    dependency.remove!(actor: Current.user)
    return_to_work("Dependency removed. History retained.")
  end

  def note
    ImpactNote.create!(project: @project, subject: @item, user: Current.user, body: params[:body], mention_references: params[:mention_references] || "[]")
    return_to_work("Impact note recorded.")
  end

  private
    def set_work
      klass = WorkDependency::KINDS[params[:kind]]
      raise ActiveRecord::RecordNotFound unless klass
      @item = public_find(klass.where(project: @project), :id)
    end

    def return_to_work(notice)
      redirect_to studio_project_edit_work_item_path(@studio, @project, kind: params[:kind], id: @item.to_param), notice: notice
    end
end
