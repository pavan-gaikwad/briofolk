# @impl STUDIO_FOUNDATION.isolation
# @impl STUDIO_FOUNDATION.signup
class StudiosController < ApplicationController
  include StudioAccess
  include StudioTaskWorkspace
  skip_before_action :set_studio, only: %i[ index new create ]

  around_action :with_studio_owner, only: :update

  def index
    @studios = Current.user.studios.order(:name)
  end

  def show
    load_studio_tasks(home: true)
    @activities = StudioActivity.for(@studio, visible_to: Current.user)
    @activity_filter = params[:activity_filter].to_s.strip.first(200)
    if @activity_filter.present?
      @activities.select! { |event| [ event.project.title, event.title, event.author, event.excerpt ].join(" ").downcase.include?(@activity_filter.downcase) }
    end
  end

  # @impl STUDIO_FOUNDATION.shell
  def default
    membership = Current.user.memberships.find_by!(studio: @studio)
    enabled = params.key?(:default) ? ActiveModel::Type::Boolean.new.cast(params[:default]) : !membership.default_studio?
    membership.set_default!(enabled)
    redirect_back fallback_location: params[:return_to] == "studio" ? studio_path(@studio) : studios_path,
      notice: enabled ? "Default studio updated." : "Default studio cleared.", status: :see_other
  end

  def new
    @studio = Studio.new
  end

  def create
    @studio = Studio.new(params.expect(studio: [ :name, :currency, :time_zone ]))
    if @studio.valid?
      Studio.transaction do
        @studio.save!
        membership = @studio.memberships.create!(user: Current.user)
        if params[:studio_email].present?
          @identity = membership.create_email_identity!(address: params[:studio_email], requested_by: Current.user)
        end
      end
      if @identity
        token = @identity.issue!(address: @identity.address, user: Current.user)
        StudioIdentityMailer.verification(@identity, token).deliver_now
      end
      redirect_to @studio, notice: @identity ? "Studio created. Verify your studio email using the link we sent." : "Studio created."
    else
      render :new, status: :unprocessable_entity
    end
  rescue Resend::Error, Timeout::Error, SocketError, IOError, SystemCallError
    redirect_to edit_studio_path(@studio), alert: "Studio created, but the verification email could not be sent. Retry in Studio identities."
  rescue ActiveRecord::RecordInvalid => error
    @studio.errors.add(:base, error.record.errors.full_messages.to_sentence)
    render :new, status: :unprocessable_entity
  end

  def edit
  end

  def update
    if @studio.update(params.expect(studio: [ :name, :currency, :time_zone, :client_item_visibility_enabled, :pm_assistant_enabled ]))
      redirect_to @studio, notice: "Studio updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end
end
