# @impl STUDIO_FOUNDATION.isolation
# @impl STUDIO_CLIENTS.people
# @impl STUDIO_CLIENTS.affiliation
# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.identity
# @impl COLLABORATIVE_MENTIONS.audience
class Person < ApplicationRecord
  def project = nil
  include Mentionable
  def mention_fields = %w[notes]
  include PublicId
  def public_label = name
  belongs_to :studio
  belongs_to :user, optional: true
  belongs_to :client, optional: true
  has_many :engagements, dependent: :restrict_with_error

  normalizes :name, with: ->(value) { value.strip }
  normalizes :email_address, with: ->(value) { Person.normalize_email(value) }
  validates :name, presence: true, length: { maximum: 100 }
  validates :email_address, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }, length: { maximum: 254 }, uniqueness: { scope: :studio_id }
  validates :phone, length: { maximum: 40 }
  validates :notes, length: { maximum: 4000 }
  validate :client_belongs_to_studio

  def self.normalize_email(value)
    value.to_s.strip.downcase
  end

  def studio_name
    user ? user.name_in(studio) : name
  end

  def studio_email
    email_address
  end

  private
    def client_belongs_to_studio
      errors.add(:client, "must belong to this studio") if client && client.studio_id != studio_id
    end
end
