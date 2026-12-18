# @impl STUDIO_FOUNDATION.isolation
module StudioAccess
  extend ActiveSupport::Concern
  included do
    before_action :set_studio
    helper_method :studio_owner?
  end

  private
    # @impl REPEAT_COLLABORATION.team
    def studio_owner?
      @studio&.owner?(Current.user)
    end

    def require_studio_owner
      head :forbidden unless studio_owner?
    end

    def with_studio_owner
      @studio.with_lock do
        require_studio_owner
        yield unless performed?
      end
    end

    def set_studio
      key = params.key?(:studio_id) ? :studio_id : :id
      @studio = public_find(Current.user.studios, key)
    end
end
