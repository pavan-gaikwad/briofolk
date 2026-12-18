# @impl STUDIO_FOUNDATION.isolation
# @impl STUDIO_CLIENTS.people
class Membership < ApplicationRecord
  include PublicId
  def public_label = name
  # @impl REPEAT_COLLABORATION.team
  validates :role, inclusion: { in: %w[owner member] }
  before_create :assign_initial_owner

  # @impl STUDIO_FOUNDATION.sessions
  def set_default!(enabled)
    user.with_lock do
      user.memberships.where(default_studio: true).where.not(id: id).update_all(default_studio: false) if enabled
      reload.update!(default_studio: enabled)
    end
  end

  def owner?
    role == "owner"
  end

  belongs_to :studio
  belongs_to :user
  has_one :email_identity, as: :owner, dependent: :destroy
  validates :display_name, length: { maximum: 100 }
  normalizes :display_name, with: ->(value) { value&.strip }

  def name
    display_name.presence || user.name
  end

  def notification_email
    studio.people.find_by(user: user)&.email_address || user.email_address
  end

  def person
    studio.people.find_by(user: user)
  end

  def activate_email!(address)
    normalized = Person.normalize_email(address)
    studio.with_lock do
      target = person || raise(ActiveRecord::RecordNotFound)
      if studio.people.where.not(id: target.id).exists?(email_address: normalized)
        raise ActiveRecord::RecordNotUnique, "This email is already used in this studio."
      end
      target.update!(email_address: normalized)
    end
  end
  validates :user_id, uniqueness: { scope: :studio_id }
  after_create :create_studio_person

  private
    def assign_initial_owner
      studio.lock!
      self.role = studio.memberships.exists? ? "member" : "owner"
    end

    def create_studio_person
      person = studio.people.find_by(user: user) || studio.people.find_or_initialize_by(email_address: user.email_address)
      person.update!(user: user, name: name)
    end
end
