# @impl STUDIO_FOUNDATION.signup
class RegistrationsController < ApplicationController
  allow_unauthenticated_access
  before_action :set_invitation
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to new_registration_path, alert: "Try again in a few minutes." }

  def new
    @user = User.new(email_address: @invitation&.email_address)
    @studio = Studio.new
  end

  def create
    @user = User.new(params.expect(user: [ :name, :email_address, :password, :password_confirmation ]))
    @user.email_address = @invitation.email_address if @invitation
    @studio = Studio.new(name: params[:studio_name])
    valid_user = @user.valid?
    valid_studio = @invitation || @studio.valid?
    unless valid_user && valid_studio
      return render :new, status: :unprocessable_entity
    end

    User.transaction do
      @user.save!
      unless @invitation
        @studio.save!
        membership = @studio.memberships.create!(user: @user)
        @identity = membership.create_email_identity!(address: params[:studio_email], requested_by: @user) if params[:studio_email].present?
      end
    end
    start_new_session_for @user
    if @identity
      token = @identity.issue!(address: @identity.address, user: @user)
      StudioIdentityMailer.verification(@identity, token).deliver_now
      flash[:notice] = "Verify your studio email using the link we sent. Your login email stays the same."
    end
    redirect_to(@invitation ? invitation_path(token: params[:token]) : studio_path(@studio))
  rescue Resend::Error, Timeout::Error, SocketError, IOError, SystemCallError
    redirect_to edit_studio_path(@studio), alert: "Studio created, but verification email could not be sent. Retry in Studio identities."
  rescue ActiveRecord::RecordInvalid => error
    @studio.errors.add(:base, error.record.errors.full_messages.to_sentence)
    render :new, status: :unprocessable_entity
  rescue ActiveRecord::RecordNotUnique
    @user.errors.add(:email_address, "is already registered. Please sign in.")
    render :new, status: :unprocessable_entity
  end

  private
    def set_invitation
      @invitation = Invitation.find_pending!(params[:token]) if params[:token].present?
      redirect_to root_path if authenticated?
    end
end
