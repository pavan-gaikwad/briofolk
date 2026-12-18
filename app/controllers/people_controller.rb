# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.audience
# @impl STUDIO_CLIENTS.people
# @impl STUDIO_CLIENTS.affiliation
# @impl STUDIO_CLIENTS.ui
class PeopleController < ApplicationController
  include StudioAccess
  prepend_before_action :reject_live_guest
  before_action :set_person, only: %i[show edit update]

  def index
    @query = params[:q].to_s
    if @query.length > 200
      @people = @studio.people.none
      flash.now[:alert] = "Search must be 200 characters or fewer."
      return render :index, status: :unprocessable_entity
    end
    @people = @studio.people.includes(:client).order(:name)
    if @query.present?
      term = "%#{ActiveRecord::Base.sanitize_sql_like(@query.strip)}%"
      @people = @people.where(<<~SQL.squish, term: term)
        people.name ILIKE :term OR people.email_address ILIKE :term OR EXISTS (
          SELECT 1 FROM memberships directory_memberships
          JOIN users directory_users ON directory_users.id = directory_memberships.user_id
          WHERE directory_memberships.studio_id = people.studio_id
            AND directory_memberships.user_id = people.user_id
            AND COALESCE(NULLIF(directory_memberships.display_name, ''), directory_users.name) ILIKE :term
        )
      SQL
    end
  end

  def show
  end

  def new
    @person = @studio.people.new
  end

  def create
    @person = @studio.people.new(person_create_params)
    assign_client(@person) if params.dig(:person)&.key?(:client_id)
    if @person.save
      redirect_to [ @studio, @person ], notice: "Person created."
    else
      render :new, status: :unprocessable_entity
    end
  rescue ActiveRecord::RecordNotFound
    raise
  rescue ActiveRecord::RecordNotUnique
    @person.errors.add(:email_address, "has already been taken")
    render :new, status: :unprocessable_entity
  end

  def edit
  end

  def update
    submitted_email = params.dig(:person, :email_address)
    if submitted_email.present? || params.dig(:person)&.key?(:email_address)
      unless Person.normalize_email(submitted_email) == @person.email_address
        @person.assign_attributes(person_update_params.except(:email_address, :client_id))
        @person.errors.add(:email_address, "cannot be changed here. Add a new person for a different address.")
        return render :edit, status: :unprocessable_entity
      end
    end
    @person.assign_attributes(person_update_params.except(:email_address, :client_id))
    assign_client(@person) if params.dig(:person)&.key?(:client_id)
    if @person.save
      redirect_to [ @studio, @person ], notice: "Person updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def affiliation
    person_id = params[:person_id].presence
    email = params[:email].presence
    if person_id.present? == email.present?
      return render plain: "Choose one person or email.", status: :unprocessable_entity
    end
    @person = person_id ? @studio.people.find(person_id) : find_person_by_email(email)
    @person.client = params[:client_id].present? ? @studio.clients.find(params[:client_id]) : nil
    @person.save!
    redirect_to @person.client ? [ @studio, @person.client ] : [ @studio, @person ], notice: "Contact updated."
  rescue ActiveRecord::RecordInvalid => error
    render plain: error.record.errors.full_messages.to_sentence, status: :unprocessable_entity
  end

  private
    def reject_live_guest
      guest = GuestSession.find_by(id: cookies.signed[:guest_session_id])
      raise ActiveRecord::RecordNotFound if guest&.expires_at&.future? && guest.engagement.live?
    end

    def set_person
      @person = public_find(@studio.people, :id)
    end

    def find_person_by_email(email)
      normalized = Person.normalize_email(email)
      unless normalized.match?(URI::MailTo::EMAIL_REGEXP) && normalized.length <= 254
        invalid = @studio.people.new(email_address: email)
        invalid.errors.add(:email_address, "is invalid")
        raise ActiveRecord::RecordInvalid, invalid
      end
      @studio.people.find_by!(email_address: normalized)
    end

    def assign_client(person)
      person.client = params.dig(:person, :client_id).present? ? @studio.clients.find(params.dig(:person, :client_id)) : nil
    end

    def person_create_params
      params.expect(person: %i[name email_address phone notes mention_references]).to_h
    end

    def person_update_params
      params.expect(person: %i[name email_address phone notes client_id mention_references]).to_h
    end
end
