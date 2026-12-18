# @impl STUDIO_FOUNDATION.signup
# @impl STUDIO_FOUNDATION.sessions
class User < ApplicationRecord
  has_many :pm_assistant_threads, dependent: :destroy
  has_many :pm_assistant_runs, dependent: :destroy

  # @impl STUDIO_FOUNDATION.shell
  has_many :task_reads, dependent: :destroy
  has_many :project_preferences, dependent: :destroy
  has_secure_password
  has_many :sessions, dependent: :destroy
  has_many :memberships, dependent: :destroy
  has_many :studios, through: :memberships
  normalizes :email_address, with: ->(value) { value.strip.downcase }
  normalizes :name, with: ->(value) { value.strip }

  validates :name, presence: true, length: { maximum: 100 }
  validates :email_address, format: { with: URI::MailTo::EMAIL_REGEXP }, length: { maximum: 254 },
    uniqueness: { message: "is already registered. Please sign in." }
  validates :password, presence: true, if: -> { new_record? || !password.nil? }
  validates :password_confirmation, presence: true, if: -> { password.present? }
  validates :password, confirmation: true
  validate :password_length

  def default_studio
    memberships.find_by(default_studio: true)&.studio
  end

  def landing_studio
    return studios.first if studios.one?
    default_studio if studios.many?
  end

  def name_in(studio)
    studio ? memberships.find_by(studio: studio)&.name || name : name
  end

  private
    def password_length
      if password.present? && !password.bytesize.between?(12, 72)
        errors.add(:password, "must be between 12 and 72 bytes")
      end
    end
end
