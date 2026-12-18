# @impl PROJECT_WORK.home
module ProjectAccess
  extend ActiveSupport::Concern
  include StudioAccess
  included { before_action :set_project }

  private
    def set_project
      key = params.key?(:project_id) ? :project_id : :id
      @project = public_find(@studio.projects.visible_to(Current.user), key)
      return unless @project
      preference = ProjectPreference.find_by(user: Current.user, project: @project) || ProjectPreference.create_or_find_by!(user: Current.user, project: @project)
      ProjectPreference.where(id: preference.id).where("last_accessed_at IS NULL OR last_accessed_at < ?", 30.seconds.ago).update_all(last_accessed_at: Time.current)
    end
end
