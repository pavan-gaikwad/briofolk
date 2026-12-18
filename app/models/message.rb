# @impl COLLABORATIVE_MENTIONS.identity
# @impl GUEST_COLLABORATION.conversations
class Message < ApplicationRecord
  include CollaborationAuthor
  include Mentionable
  # @impl REPEAT_COLLABORATION.notifications
  after_create { Notification.publish(self) }
  belongs_to :conversation
  has_many :artifacts, as: :owner, dependent: :restrict_with_error
  validates :body, length: { maximum: 4000 }
  validate { errors.add(:body, "or an artifact is required") if body.blank? && artifacts.empty? }
  attr_accessor :mention_ids
  before_validation :resolve_mentions, on: :create

  def mentions_person?(person_id)
    mentions_all? || directly_mentions_person?(person_id)
  end

  def directly_mentions_person?(person_id)
    mention_references.any? { |ref| ref["person_id"] == person_id } || mentions.any? { |mention| mention["person_id"] == person_id }
  end

  def mentions_all?
    body.to_s.match?(/(?<![[:alnum:]_@])@all(?![[:alnum:]_-])/i)
  end

  private def resolve_mentions
    return if defined?(@mention_references)
    ids = Array(mention_ids).map(&:to_s).reject(&:blank?).uniq - [ "all" ]
    self.mentions = []
    return if ids.empty? || conversation.nil?
    people = conversation.mentionable_people.where(id: ids).to_a
    if people.size != ids.size
      errors.add(:mentions, "must be people with access to this conversation")
      return
    end
    self.mentions = people.filter_map do |person|
      name = person.studio_name
      { "person_id" => person.id, "name" => name } if body.to_s.include?("@#{name}")
    end
  end

  delegate :project, to: :conversation, allow_nil: true
end
