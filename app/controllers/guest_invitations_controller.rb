# @impl GUEST_COLLABORATION.access
class GuestInvitationsController < ApplicationController
  allow_unauthenticated_access
  layout "guest"
  rescue_from ActiveRecord::RecordNotFound do
    render "guest_invitations/unavailable", status: :not_found
  end
  before_action { @engagement = Engagement.from_token!(params[:token]) }

  def show
  end

  def create
    guest_session = @engagement.accept!(params[:token])
    cookies.signed[:guest_session_id] = { value: guest_session.id, expires: guest_session.expires_at, httponly: true, same_site: :lax, secure: Rails.env.production? }
    redirect_to guest_room_path
  end
end
