# @impl STUDIO_CLIENTS.people
class StudioIdentitiesController < ApplicationController
  include StudioAccess
  before_action :set_owner
  around_action :authorize_shared_identity
  rate_limit to: 8, within: 1.hour, only: :update

  def update
    input = params.expect(identity: %i[address display_name])
    if @owner.is_a?(Membership)
      @owner.update!(display_name: input[:display_name])
    end
    if input[:address].blank?
      @owner.activate_email!(@owner.user.email_address) if @owner.is_a?(Membership)
      @owner.email_identity&.destroy!
      redirect_to edit_studio_path(@studio), notice: "Using the default email identity."
      return
    end
    @identity = @owner.email_identity || @owner.build_email_identity(address: input[:address], requested_by: Current.user)
    @identity.save! if @identity.new_record?
    if @identity.verified_at && @identity.address == input[:address].strip.downcase
      redirect_to edit_studio_path(@studio), notice: "Studio profile updated."
      return
    end
    token = @identity.issue!(address: input[:address], user: Current.user)
    StudioIdentityMailer.verification(@identity, token).deliver_now
    redirect_to edit_studio_path(@studio), notice: "Verification email sent. Your new address will be used after you verify it."
  rescue Resend::Error, Timeout::Error, SocketError, IOError, SystemCallError
    redirect_to edit_studio_path(@studio), alert: "Profile saved, but the verification email could not be sent. Use Save and verify to retry."
  rescue ActiveRecord::RecordNotUnique
    redirect_to edit_studio_path(@studio), alert: "This email is already used in this studio."
  rescue ActiveRecord::RecordInvalid => error
    redirect_to edit_studio_path(@studio), alert: error.record.errors.full_messages.to_sentence
  end

  def show
    @identity = @owner.email_identity || raise(ActiveRecord::RecordNotFound)
    raise ActiveRecord::RecordNotFound unless @identity.requested_by_id == Current.user.id
    @token = params[:token]
  end

  def confirm
    @identity = @owner.email_identity || raise(ActiveRecord::RecordNotFound)
    EmailIdentity.transaction do
      @identity.verify!(params[:token], user: Current.user)
      @owner.activate_email!(@identity.address) if @owner.is_a?(Membership)
    end
    redirect_to edit_studio_path(@studio), notice: "Email verified for #{@studio.name}. Your login email is unchanged."
  rescue ActiveRecord::RecordNotUnique
    redirect_to edit_studio_path(@studio), alert: "This email is already used in this studio."
  end

  private
    # @impl REPEAT_COLLABORATION.team
    def authorize_shared_identity(&action)
      @owner.is_a?(Studio) ? with_studio_owner(&action) : action.call
    end

    def set_owner
      @owner = case params[:kind]
      when "personal" then @studio.memberships.find_by!(user: Current.user)
      when "studio" then @studio
      else raise ActiveRecord::RecordNotFound
      end
    end
end
