# @impl COLLABORATIVE_MENTIONS.identity
# @impl REPEAT_COLLABORATION.notifications
# @impl REPEAT_COLLABORATION.delivery
class Notification < ApplicationRecord
  include PublicId
  belongs_to :studio
  belongs_to :user, optional: true
  belongs_to :engagement, optional: true
  belongs_to :source, polymorphic: true, optional: true
  validates :source, presence: true, on: :create
  scope :mentions, -> { where(mention: true) }
  scope :fyi, -> { where(mention: false) }
  scope :unread, -> { where(read_at: nil) }
  scope :pending, -> { where(delivered_at: nil, suppressed_at: nil).where("retry_at <= ?", Time.current) }

  def self.for_guest(guest)
    return none unless guest.live? && guest.accepted_at?
    visible = where(engagement: guest).includes(:source).select do |notification|
      source = notification.source
      if notification.mention? && !source.is_a?(Message) && source.respond_to?(:mention_guests)
        source.mention_guests.exists?(id: guest.id)
      else
        case source
        when BoardPost, Comment then source.mention_guests.exists?(id: guest.id)
        when Task then guest.assigned_tasks.exists?(id: source.id)
        when Message then source.conversation.mentionable_people.exists?(id: guest.person_id)
        when Submission then guest.deliverables.exists?(id: source.deliverable_id)
        when Review then guest.deliverables.exists?(id: source.submission.deliverable_id)
        else false
        end
      end
    end
    where(id: visible.map(&:id))
  end

  def self.for_member(studio, user)
    return none unless studio.memberships.exists?(user: user)
    visible = where(studio: studio, user: user).includes(:source).select { |notification| notification.visible_to?(user) }
    where(id: visible.map(&:id))
  end

  def self.publish(source)
    project = source.is_a?(Review) ? source.submission.project : source.project
    studio = project.studio
    actor_id = source.respond_to?(:user_id) ? (source.user_id || source.engagement&.person&.user_id) : Current.user&.id
    guest_actor_id = source.respond_to?(:engagement_id) ? source.engagement_id : nil
    members = studio.memberships.includes(:user)
    members = members.where(user_id: project.project_memberships.select(:user_id)) if project.private?
    guests = []
    label = case source
    when BoardPost
      return unless source.visible_to_clients? && studio.client_item_visibility_enabled?
      guests = source.mention_guests
      members = []
      "New message board post"
    when Comment
      return unless source.shared_discussion?
      guests = source.mention_guests
      members = [] unless guest_actor_id
      guest_actor_id ? "Client commented" : "New comment"
    when Message
      guests = source.conversation.project_chat? ? source.conversation.active_guests : [ source.conversation.engagement ].compact
      "New message"
    when Submission
      guests = Engagement.joins(:deliverable_shares).where(deliverable_shares: { deliverable_id: source.deliverable_id }, kind: "client")
      "Work ready for review"
    when Review
      guests = Engagement.joins(:deliverable_shares).where(deliverable_shares: { deliverable_id: source.submission.deliverable_id })
      source.outcome == "approved" ? "Work approved" : "Changes requested"
    when Task
      members = members.where(user_id: source.assignee&.user_id)
      guests = Engagement.for_projects([ project.id ]).where(person_id: source.assignee_id, closed_at: nil)
        .where.not(accepted_at: nil).where("access_until > ?", Time.current)
      "Task assigned to you"
    else
      raise ArgumentError, "Unsupported notification event"
    end
    key = "#{source.class.name}:#{source.id}"
    key += ":#{source.lock_version}" if source.is_a?(Task)
    members.each do |member|
      person_id = member.person&.id if source.is_a?(Message)
      next if member.user_id == actor_id && !(source.is_a?(Message) && source.directly_mentions_person?(person_id))
      mentioned = source.is_a?(Message) && source.mentions_person?(person_id)
      create!(studio: studio, user: member.user, source: source, event_key: key, mention: mentioned, label: mentioned ? "Mentioned you" : label)
    end
    guests.each do |guest|
      next unless guest.live? && guest.accepted_at
      self_tagged = source.is_a?(Message) && source.directly_mentions_person?(guest.person_id)
      next if (guest.id == guest_actor_id || (actor_id && guest.person.user_id == actor_id)) && !self_tagged
      mentioned = source.is_a?(Message) && source.mentions_person?(guest.person_id)
      create!(studio: studio, engagement: guest, source: source, event_key: key, mention: mentioned, label: mentioned ? "Mentioned you" : label)
    end
  end

  def linked_project
    return unless source
    source.is_a?(Review) ? source.submission.project : source.project
  end

  def visible_to?(user)
    project = linked_project
    return false unless source
    return false if (source.is_a?(BoardPost) || source.is_a?(Comment)) && !project&.visible_to?(user)
    work = case source
    when Comment then source.commentable
    when ImpactNote then source.subject
    when WorkDependency then source.dependent
    end
    return false if work.is_a?(Task) && work.deleted_at?
    if source.respond_to?(:mentionable_people) && mention?
      source.mentionable_people.exists?(user_id: user.id)
    else
      project.present? && project.visible_to?(user)
    end
  end

  def accessible?
    return false unless source
    user_id ? self.class.for_member(studio, user).exists?(id: id) : self.class.for_guest(engagement).exists?(id: id)
  end

  def email_enabled?
    return false unless accessible? && read_at.nil?
    if source.is_a?(Task) && !mention?
      assigned = user_id ? source.assignee&.user_id == user_id : source.assignee_id == engagement.person_id
      return false unless assigned && !Task::CLOSED_STATUSES.include?(source.status)
    end
    user_id ? studio.memberships.find_by(user: user)&.email_notifications? : engagement.email_notifications?
  end

  def email_address
    user_id ? studio.memberships.find_by!(user: user).notification_email : engagement.person.email_address
  end

  def context_label
    case source
    when Client, Person then source.name
    when Message then "#{source.project.title} · #{source.conversation.title} · #{source.author_name}"
    when Submission then "#{source.project.title} · #{source.deliverable.title}"
    when Review then "#{source.submission.project.title} · #{source.submission.deliverable.title}"
    when BoardPost, Task then "#{source.project.title} · #{source.title}"
    when Comment then "#{source.project.title} · #{source.subject_label}"
    else linked_project&.title
    end
  end

  def destination
    routes = Rails.application.routes.url_helpers
    if engagement_id
      case source
      when BoardPost then return routes.board_post_guest_room_path(post_id: source.to_param)
      when Comment
        subject = source.commentable
        return routes.board_post_guest_room_path(post_id: subject.to_param, anchor: "comment-#{source.id}") if subject.is_a?(BoardPost)
        return routes.guest_room_path(anchor: "shared-task-#{subject.to_param}") if subject.is_a?(Task)
      when Task
        shared = source.visible_to_clients? && engagement.kind == "client" && !engagement.assigned_tasks.exists?(id: source.id)
        return routes.guest_room_path(anchor: shared ? "shared-task-#{source.to_param}" : "guest-tasks")
      end
    end
    return routes.guest_room_path(chat_project_id: source.is_a?(Message) && source.conversation.project_chat? ? source.project.id : nil, anchor: source.is_a?(Message) ? "message-#{source.id}" : nil) if engagement_id
    return routes.studio_client_path(studio, source) if source.is_a?(Client)
    return routes.studio_person_path(studio, source) if source.is_a?(Person)
    project = linked_project
    case source
    when Message
      source.conversation.project_chat? ? routes.studio_project_conversations_path(studio, project, anchor: "message-#{source.id}") : routes.studio_project_conversation_path(studio, project, source.conversation, anchor: "message-#{source.id}")
    when Submission then routes.studio_project_submission_path(studio, project, source.deliverable)
    when Review then routes.studio_project_submission_path(studio, project, source.submission.deliverable)
    when Task then mention? ? routes.studio_project_task_path(studio, project, source) : routes.work_studio_project_path(studio, project)
    when Project then routes.studio_project_path(studio, source)
    when Phase, Milestone, Deliverable then routes.studio_project_edit_work_item_path(studio, project, kind: source.model_name.plural, id: source.to_param)
    when BoardPost then routes.studio_project_board_post_path(studio, project, source)
    when Decision then routes.studio_project_decision_path(studio, project, source)
    when DecisionChange then routes.studio_project_decision_path(studio, project, source.decision)
    when Conversation then routes.studio_project_conversation_path(studio, project, source)
    when Engagement then routes.studio_project_engagement_path(studio, project, source)
    when MoneyEntry then routes.studio_project_money_entry_path(studio, project, source)
    when MoneyChange, Settlement then routes.studio_project_money_entry_path(studio, project, source.money_entry)
    when WorkDependency, ImpactNote
      item = source.is_a?(WorkDependency) ? source.dependent : source.subject
      routes.studio_project_edit_work_item_path(studio, project, kind: item.model_name.plural, id: item.to_param, anchor: "#{source.model_name.singular}-#{source.id}")
    when Comment
      subject = source.commentable
      if subject.is_a?(BoardPost)
        routes.studio_project_board_post_path(studio, project, subject, anchor: "comment-#{source.id}")
      elsif subject.is_a?(Decision)
        routes.studio_project_decision_path(studio, project, subject, anchor: "comment-#{source.id}")
      else
        key = subject.is_a?(Task) ? :task_id : :artifact_id
        routes.studio_project_comments_path(studio, project, **{ key => subject.to_param }, anchor: "comment-#{source.id}")
      end
    end
  end

  # Serialize delivery with both owner setting changes and guest revocation.
  def with_delivery_lock(&block)
    engagement_id ? engagement.with_access_write_lock(&block) : studio.with_lock(&block)
  end

  def self.deliver_pending(limit: 100)
    # ponytail: one small database outbox; use a job queue if sustained delivery volume requires it.
    pending.order(:id).limit(limit).pluck(:id).each do |id|
      notification = find_by(id: id)
      next unless notification
      notification.with_delivery_lock do
        notification.with_lock do
          next unless notification.delivered_at.nil? && notification.suppressed_at.nil? && notification.retry_at <= Time.current
          unless notification.email_enabled?
            notification.update!(suppressed_at: Time.current)
            next
          end
          begin
            NotificationMailer.attention(notification).deliver_now
            notification.update!(delivered_at: Time.current, attempts: notification.attempts + 1)
          rescue Resend::Error, Timeout::Error, SocketError, IOError, SystemCallError => error
            attempts = notification.attempts + 1
            notification.update!(attempts: attempts, retry_at: Time.current + [ 2**[ attempts, 10 ].min * 30, 3600 ].min.seconds)
            Rails.logger.error("Notification #{notification.id} email failed: #{error.class}")
          end
        end
      end
    end
  end
end
