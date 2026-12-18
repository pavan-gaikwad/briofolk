# @impl GUEST_COLLABORATION.access
module GuestAccess
  extend ActiveSupport::Concern
  included do
    allow_unauthenticated_access
    layout "guest"
    before_action :set_guest
    around_action :with_live_guest
  end

  private
    def set_guest
      @guest_session = GuestSession.find_by!(id: cookies.signed[:guest_session_id])
      @engagement = @guest_session.engagement
    end

    def with_live_guest
      # Serialize guest operations with share removal, resend and closure at the engagement boundary.
      # Guest writes and lazy project-chat creation can run mention validation.
      lock = request.get? && params[:chat_project_id].blank? ? :with_lock : :with_access_write_lock
      @engagement.public_send(lock) do
        @guest_session.reload
        raise ActiveRecord::RecordNotFound unless @guest_session.expires_at.future? && @engagement.live?
        @guest_authorized = true
        yield
      end
    end
end
