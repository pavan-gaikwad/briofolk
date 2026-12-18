# @impl STUDIO_FOUNDATION.invites
class InvitationsController < ApplicationController
  include StudioAccess
  skip_before_action :set_studio, only: %i[ show update ]
  allow_unauthenticated_access only: :show
  before_action :set_invitation, only: %i[ show update ]

  around_action :with_studio_owner, only: %i[create destroy]

  def show
    resume_session
    session[:return_to_after_authenticating] = invitation_path(token: params[:token])
  end

  def create
    email = params.expect(invitation: [ :email_address ])[:email_address].to_s.strip.downcase
    @invitation = @studio.invitations.find_or_initialize_by(email_address: email)
    token = @invitation.issue
    if token
      InvitationMailer.invite(@invitation, token).deliver_now
      redirect_to @studio, notice: "Invitation sent to #{email}."
    else
      render :new, status: :unprocessable_entity
    end
  rescue ActiveRecord::RecordNotUnique
    redirect_to @studio, alert: "An invitation was just updated. Please try again."
  end

  def update
    @invitation.accept!(Current.user, token: params[:token])
    session.delete(:return_to_after_authenticating)
    redirect_to @invitation.studio, notice: "Welcome to #{@invitation.studio.name}."
  rescue Invitation::EmailMismatch
    render :show, status: :forbidden
  end

  def destroy
    invitation = public_find(@studio.invitations, :id)
    return if performed?
    invitation.with_lock { invitation.update!(revoked_at: Time.current) }
    redirect_to @studio, notice: "Invitation revoked.", status: :see_other
  end

  private
    def set_invitation
      @invitation = Invitation.find_pending!(params[:token])
    end
end
