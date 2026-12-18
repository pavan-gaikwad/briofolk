# @impl PM_ASSISTANT.availability
# @impl PM_ASSISTANT.scope
# @impl PM_ASSISTANT.quota
module PmAssistantAccess
  extend ActiveSupport::Concern
  include StudioAccess

  included do
    prepend_before_action { head :not_found unless resume_session }
    before_action :require_pm_assistant_available
    rescue_from ActiveRecord::RecordNotFound, PmAgent::Errors::TerminalError do
      render json: { error: "Resource unavailable" }, status: :not_found
    end
  end

  private
    def require_pm_assistant_available
      head :not_found unless @studio.pm_assistant_available?
    end

    def personal_threads = @studio.pm_assistant_threads.where(user: Current.user)

    def load_thread
      @thread = public_find(personal_threads, request.path_parameters.key?(:id) ? :id : :thread_id)
    end

    def assistant_context(**options)
      PmAgent::Context.new(studio: @studio, user: Current.user, thread: @thread, **options)
    end

    def usage
      { used: PmAssistantRun.monthly_used_for(@studio), limit: @studio.pm_assistant_monthly_limit }
    end

    def check_quota
      counts = usage
      if counts[:used] >= counts[:limit]
        render json: { error: "Monthly turn limit reached", usage: counts }, status: :too_many_requests
      end
    end

    def thread_json
      project_id = @studio.projects.visible_to(Current.user).where(id: @thread.project_id).pick(:public_id) if @thread.project_id
      @thread.slice(:public_id, :title, :last_active_at, :display_messages).merge(project_id: project_id, pending_confirmation: @thread.signed_pending_card)
    end
end
