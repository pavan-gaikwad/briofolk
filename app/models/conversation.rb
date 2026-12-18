# @impl COLLABORATIVE_MENTIONS.identity
# @impl GUEST_COLLABORATION.conversations
class Conversation < ApplicationRecord
  include PublicId
  include Mentionable
  def mention_fields = %w[title]
  def mention_guests = project_chat? ? active_guests : Engagement.where(id: engagement_id, closed_at: nil).where.not(accepted_at: nil).where("access_until > ?", Time.current)
  def public_label = title
  belongs_to :project
  belongs_to :engagement, optional: true
  has_many :messages, dependent: :restrict_with_error
  def self.group_for(project)
    project.with_lock { project.conversations.find_or_create_by!(project_chat: true) { |chat| chat.title = "Project chat" } }
  end

  def active_guests
    Engagement.for_projects([ project_id ]).where(closed_at: nil).where("access_until > ?", Time.current).where.not(accepted_at: nil)
  end

  def mentionable_people
    people = project.studio.people
    members = people.where(user_id: project.studio.memberships.select(:user_id))
    members = members.where(user_id: project.project_memberships.select(:user_id)) if project.private?
    guest_ids = project_chat? ? active_guests.select(:person_id) : (engagement&.live? && engagement&.accepted_at ? [ engagement.person_id ] : [])
    members.or(people.where(id: guest_ids)).order(:name)
  end

  validates :title, presence: true, length: { maximum: 140 }
  validate { errors.add(:engagement, "must belong to this project") if engagement && engagement.project_id != project_id }
end
