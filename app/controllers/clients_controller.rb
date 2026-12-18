# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.audience
# @impl STUDIO_CLIENTS.registry
# @impl STUDIO_CLIENTS.individual
# @impl STUDIO_CLIENTS.ui
class ClientsController < ApplicationController
  include StudioAccess
  prepend_before_action :reject_live_guest
  before_action :set_client, only: %i[show edit update archive restore]

  def index
    @archived = params[:filter] == "archived"
    @query = params[:q].to_s
    return render(:index, status: :unprocessable_entity) if invalid_query?
    @clients = (@archived ? @studio.clients.archived : @studio.clients.active).order(:name)
    @clients = @clients.where("name ILIKE ?", "%#{ActiveRecord::Base.sanitize_sql_like(@query.strip)}%") if @query.present?
  end

  def show
  end

  def new
    @client = @studio.clients.new
    @kind = "company"
  end

  def create
    @kind = params.dig(:client, :kind).presence
    return invalid_kind unless %w[company individual].include?(@kind)
    @client = @studio.clients.new(name: params.dig(:client, :name), notes: (@kind == "company" ? params.dig(:client, :notes) : nil), mention_references: (@kind == "company" ? params.dig(:client, :mention_references) : "[]") || "[]")
    if @kind == "individual"
      create_individual
    elsif @client.save
      redirect_to [ @studio, @client ], notice: "Client created."
    else
      render :new, status: :unprocessable_entity
    end
  rescue ActiveRecord::RecordNotUnique
    @client ||= @studio.clients.new(name: params.dig(:client, :name))
    @client.errors.add(:base, "The client could not be saved because the data changed. Check the details and try again.")
    render :new, status: (@kind == "individual" ? :conflict : :unprocessable_entity)
  end

  def edit
  end

  def update
    if @client.update(client_params)
      redirect_to [ @studio, @client ], notice: "Client updated."
    else
      render :edit, status: :unprocessable_entity
    end
  rescue ActiveRecord::RecordNotUnique
    @client.errors.add(:name, "has already been taken")
    render :edit, status: :unprocessable_entity
  end

  def archive
    @client.archive!
    redirect_to studio_clients_path(@studio), notice: "Client archived."
  end

  def restore
    @client.restore!
    redirect_to [ @studio, @client ], notice: "Client restored."
  end

  private
    def reject_live_guest
      guest = GuestSession.find_by(id: cookies.signed[:guest_session_id])
      raise ActiveRecord::RecordNotFound if guest&.expires_at&.future? && guest.engagement.live?
    end

    def invalid_query?
      return false if @query.length <= 200
      @clients = @studio.clients.none
      flash.now[:alert] = "Search must be 200 characters or fewer."
      true
    end

    def set_client
      @client = public_find(@studio.clients, :id)
    end

    def create_individual
      @person = @studio.people.new(name: params.dig(:client, :name), email_address: params.dig(:client, :email_address), phone: params.dig(:client, :phone), notes: params.dig(:client, :person_notes), mention_references: params.dig(:person_notes, :mention_references) || "[]")
      if @studio.people.exists?(email_address: Person.normalize_email(@person.email_address))
        @client.errors.add(:email_address, "This email is already on a person. Add them as a contact instead.")
        return render :new, status: :unprocessable_entity
      end
      unless @client.valid? && @person.valid?
        @person.errors.full_messages.each { |message| @client.errors.add(:base, message) }
        return render :new, status: :unprocessable_entity
      end
      Client.transaction do
        @client.save!
        @person.client = @client
        @person.save!
      end
      redirect_to [ @studio, @client ], notice: "Client and contact created."
    end

    def invalid_kind
      @client = @studio.clients.new(name: params.dig(:client, :name))
      @client.errors.add(:base, "Choose Company or brand or An individual.")
      render :new, status: :unprocessable_entity
    end

    def client_params
      params.expect(client: %i[name notes mention_references])
    end
end
