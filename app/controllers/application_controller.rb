class ApplicationController < ActionController::Base
  include Authentication
  include PublicLookup
  rescue_from ActiveRecord::RecordNotFound do
    respond_to do |format|
      format.html { render "shared/not_found", status: :not_found }
      format.json { render json: { error: "This work is no longer available. Reload the page." }, status: :not_found }
    end
  end
  rescue_from PublicId::Exhausted do
    head :internal_server_error
  end
  before_action { response.headers["Cache-Control"] = "no-store" }
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes
end
