# @impl REPEAT_COLLABORATION.return
class GuestReturnsController < ApplicationController
  allow_unauthenticated_access
  layout "guest"
  CONFIRMATION = "If this email has an active guest room you have joined, we sent a link. Check your inbox."
  rate_limit to: 5, within: 15.minutes, only: :create, with: -> { redirect_to new_guest_return_path, notice: CONFIRMATION }
  rate_limit to: 3, within: 15.minutes, only: :create, name: "guest-email", by: -> { Digest::SHA256.hexdigest(params[:email_address].to_s.strip.downcase) }, with: -> { redirect_to new_guest_return_path, notice: CONFIRMATION }
  rescue_from ActiveRecord::RecordNotFound do
    render "guest_invitations/unavailable", status: :not_found
  end

  def new
  end

  def create
    email = params[:email_address].to_s.strip.downcase
    if email.length <= 254 && email.match?(URI::MailTo::EMAIL_REGEXP)
      links = Engagement.joins(:person).where(people: { email_address: email }, closed_at: nil).where.not(accepted_at: nil)
        .where("access_until > ?", Time.current).filter_map do |engagement|
          token = GuestReturnLink.issue_for(engagement)
          [ engagement, token ] if token
        end
      GuestMailer.return_access(email, links).deliver_now if links.any?
    end
    redirect_to new_guest_return_path, notice: CONFIRMATION
  rescue Resend::Error, Timeout::Error, SocketError, IOError, SystemCallError => error
    Rails.logger.error("Guest return email failed: #{error.class}")
    redirect_to new_guest_return_path, notice: CONFIRMATION
  end

  def show
    @link = GuestReturnLink.from_token!(params[:token])
  end

  def update
    guest_session = GuestReturnLink.from_token!(params[:token]).redeem!
    cookies.signed[:guest_session_id] = { value: guest_session.id, expires: guest_session.expires_at, httponly: true, same_site: :lax, secure: Rails.env.production? }
    redirect_to guest_room_path
  end
end
