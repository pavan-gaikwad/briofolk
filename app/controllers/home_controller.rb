# @impl STUDIO_FOUNDATION.shell
class HomeController < ApplicationController
  allow_unauthenticated_access only: %i[index pricing]

  def pricing
  end

  def index
    return redirect_to(Current.user.landing_studio || studios_path) if authenticated?

    @landing_scene = helpers.pick_landing_scene(params[:scene])
  end
end
