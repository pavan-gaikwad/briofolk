# @impl WORKSPACE_SEARCH.query
class SearchesController < ApplicationController
  allow_unauthenticated_access only: :show

  def show
    reject_live_guest
    return if performed?
    return redirect_to(new_session_path) unless authenticated?
    @studio = public_find(Current.user.studios, :studio_id)
    return if performed?
    @search = StudioSearch.new(@studio, params[:q], viewer: Current.user)
    status = :ok
    if @search.invalid?
      flash.now[:alert] = "Search must be 200 characters or fewer."
      status = :unprocessable_entity
    end
    if params[:panel]
      render partial: "searches/panel", layout: false, status: status
    else
      render :show, status: status
    end
  end

  private
    def reject_live_guest
      guest = GuestSession.find_by(id: cookies.signed[:guest_session_id])
      raise ActiveRecord::RecordNotFound if guest&.expires_at&.future? && guest.engagement.live?
    end
end
