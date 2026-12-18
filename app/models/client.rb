# @impl STUDIO_CLIENTS.registry
# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.identity
# @impl COLLABORATIVE_MENTIONS.audience
class Client < ApplicationRecord
  def project = nil
  include Mentionable
  def mention_fields = %w[notes]
  include PublicId
  def public_label = name
  belongs_to :studio
  has_many :people, dependent: :nullify
  has_many :projects, dependent: :restrict_with_error

  normalizes :name, with: ->(value) { value.strip }
  validates :name, presence: true, length: { maximum: 100 }, uniqueness: { scope: :studio_id, case_sensitive: false }
  validates :notes, length: { maximum: 4000 }

  scope :active, -> { where(archived_at: nil) }
  scope :archived, -> { where.not(archived_at: nil) }

  def archived?
    archived_at.present?
  end

  def archive!
    update!(archived_at: Time.current)
  end

  def restore!
    update!(archived_at: nil)
  end
end
