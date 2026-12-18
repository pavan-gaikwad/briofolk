# @impl PROJECT_WORK.board
class BoardPost < ApplicationRecord
  include PublicId
  include Mentionable

  CATEGORIES = { "announcement" => "Announcement", "update" => "Update", "pitch" => "Pitch",
    "question" => "Question", "fyi" => "FYI" }.freeze

  belongs_to :project
  belongs_to :user
  has_many :comments, as: :commentable, dependent: :destroy
  has_many :artifacts, as: :owner, dependent: :destroy

  scope :ordered, -> { order(Arel.sql("pinned_at IS NULL ASC, pinned_at DESC"), updated_at: :desc, id: :desc) }

  validates :title, presence: true, length: { maximum: 140 }
  validates :body, presence: true, length: { maximum: 20_000 }
  validates :category, inclusion: { in: CATEGORIES.keys }
  validates :visible_to_clients, inclusion: { in: [ true, false ] }
  validate on: :create do
    if visible_to_clients? && !project&.studio&.client_item_visibility_enabled?
      errors.add(:visible_to_clients, "is disabled in studio settings")
    end
  end
  validate on: :update do
    errors.add(:visible_to_clients, "cannot be changed after creation") if will_save_change_to_visible_to_clients?
  end

  after_create { Notification.publish(self) if visible_to_clients? }

  def public_label = title
  def mention_studio = project&.studio
  def mention_fields = %w[title body]
  def pinned? = pinned_at.present?
  def category_label = CATEGORIES.fetch(category)
  def editable_by?(viewer) = viewer && (user_id == viewer.id || project.studio.owner?(viewer))
end
