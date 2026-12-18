# @impl COLLABORATIVE_MENTIONS.identity
# @impl COLLABORATIVE_MENTIONS.audience
# @impl COLLABORATIVE_MENTIONS.inbox
module Mentionable
  extend ActiveSupport::Concern

  included do
    before_validation { mention_studio.lock! if mention_studio&.persisted? }
    has_many :mention_occurrences, as: :source, class_name: "Mention", dependent: :destroy
    before_validation :validate_mention_references
    before_validation :normalize_mention_body, if: -> { errors.empty? }
    after_save :save_mention_references
  end

  def mention_references=(value)
    @invalid_mention_json = false
    @mention_references = value.is_a?(String) ? JSON.parse(value) : value
  rescue JSON::ParserError
    @mention_references = nil
    @invalid_mention_json = true
  end

  def mention_references
    return @mention_references if defined?(@mention_references)
    mention_occurrences.order(:start).map(&:reference)
  end

  def mention_studio
    project ? project.studio : studio
  end

  def mention_guests
    guests = case self
    when Engagement then Engagement.where(id: id)
    when Task, BoardPost
      visible_to_clients? && project&.studio&.client_item_visibility_enabled? ? Engagement.for_projects([ project_id ]).where(kind: "client") : Engagement.none
    when Comment
      shared_discussion? ? Engagement.for_projects([ project_id ]).where(kind: "client") : Engagement.none
    when Submission then Engagement.joins(:deliverable_shares).where(deliverable_shares: { deliverable_id: deliverable_id })
    when Review then submission.mention_guests
    else Engagement.none
    end
    guests.where(closed_at: nil).where.not(accepted_at: nil).where("access_until > ?", Time.current)
  end

  def mentionable_people
    return conversation.mentionable_people if is_a?(Message)
    return Person.none unless mention_studio
    members = mention_studio.memberships
    if project && (project.private? || (project.new_record? && project.parent&.private?))
      ids = if project.new_record?
        project.parent&.private? ? project.parent.project_memberships.pluck(:user_id) : Array(project.invited_member_ids) + [ project.plan_actor&.id || Current.user&.id ]
      else
        project.project_memberships.select(:user_id)
      end
      members = members.where(user_id: ids)
    end
    people = mention_studio.people.where(user_id: members.select(:user_id))
    if is_a?(WorkDependency) && prerequisite
      people = people.where(id: prerequisite.mentionable_people.select(:id))
    end
    people.or(mention_studio.people.where(id: mention_guests.select(:person_id))).order(:name)
  end

  def mention_text(field)
    public_send(field).to_s
  end

  def raw_mention_text(field)
    has_attribute?(field) ? public_send("#{field}_before_type_cast").to_s : mention_text(field)
  end

  def mention_people_for(field) = mentionable_people

  def mention_fields
    [ "body" ]
  end

  def persisted_mention_references = mention_references

  private
    def validate_mention_references
      refs = mention_references
      unless !@invalid_mention_json && refs.is_a?(Array) && refs.size <= 500
        errors.add(:base, "MENTION_INVALID: Invalid mention references")
        return
      end
      previous_end = Hash.new(0)
      refs.sort_by { |ref| ref.is_a?(Hash) && ref["start"].is_a?(Integer) ? [ ref["field"].to_s, ref["start"] ] : [ "", -1 ] }.each do |ref|
        field = ref.is_a?(Hash) ? ref["field"] : nil
        text = mention_fields.include?(field) ? raw_mention_text(field) : ""
        valid = ref.is_a?(Hash) && ref.keys.all? { |key| key.is_a?(String) } && ref.keys.sort == %w[end field person_id start text] &&
          mention_fields.include?(field) && ref["start"].is_a?(Integer) && ref["end"].is_a?(Integer) &&
          ref["person_id"].is_a?(Integer) && ref["person_id"].positive? && ref["text"].is_a?(String) &&
          ref["start"] >= previous_end[field] && ref["end"] > ref["start"] && ref["end"] <= text.encode("UTF-16LE").bytesize / 2 &&
          ref["text"].start_with?("@") && ref["text"].length > 1 && Mention.slice(text, ref["start"], ref["end"]) == ref["text"] &&
          (ref["start"].zero? || Mention.slice(text, 0, ref["start"])&.match?(/\s\z/)) &&
          !Mention.slice(text, ref["end"], text.encode("UTF-16LE").bytesize / 2).to_s.match?(/\A[[:alnum:]_-]/)
        unless valid
          errors.add(:base, "MENTION_INVALID: Invalid mention references")
          next
        end
        previous_end[field] = ref["end"]
        stored = mention_occurrences.any? { |mention| mention.field == field && mention.person_id == ref["person_id"] && mention.text == ref["text"] }
        person = mention_people_for(field).find_by(id: ref["person_id"])
        if person && !stored && ref["text"] != "@#{person.studio_name}"
          errors.add(:base, "MENTION_INVALID: Invalid mention text")
        end
        retained_count = mention_occurrences.count { |mention| mention.field == field && mention.person_id == ref["person_id"] && mention.text == ref["text"] }
        submitted_count = refs.count { |item| item.is_a?(Hash) && item["field"] == field && item["person_id"] == ref["person_id"] && item["text"] == ref["text"] }
        unless person || (stored && submitted_count <= retained_count)
          errors.add(:base, "MENTION_FORBIDDEN: Mention recipient is unavailable")
        end
      end
    end

    def normalize_mention_body
      return if is_a?(Message)
      @mention_references = mention_references.map do |ref|
        raw = raw_mention_text(ref["field"])
        normalized = mention_text(ref["field"])
        normalized = raw.strip if (is_a?(Comment) && ref["field"] == "body") || ref["field"] == "title"
        offset = raw[/\A\s*/].encode("UTF-16LE").bytesize / 2
        offset = 0 if raw == normalized
        ref.merge("start" => ref["start"] - offset, "end" => ref["end"] - offset)
      end
      self.title = title.strip if mention_fields.include?("title") && title
      self.body = body.strip if is_a?(Comment) && body
    end

    def publish_mention(key, **recipient)
      if (is_a?(Comment) && shared_discussion?) || (is_a?(BoardPost) && visible_to_clients?)
        return if recipient[:user_id] && recipient[:user_id] == (user_id || try(:engagement)&.person&.user_id)
        return if recipient[:engagement_id] && recipient[:engagement_id] == try(:engagement_id)
      end
      existing = Notification.find_by(source: self, **recipient) if previously_new_record? && (is_a?(Submission) || is_a?(Review) || is_a?(BoardPost) || is_a?(Comment))
      if existing
        existing.update!(mention: true, label: "Mentioned you")
      else
        Notification.create!(studio: mention_studio, source: self, event_key: key, mention: true, label: "Mentioned you", **recipient)
      end
    end

    def save_mention_references
      old_ids = mention_occurrences.pluck(:person_id)
      refs = persisted_mention_references
      mention_occurrences.destroy_all
      refs.each do |ref|
        mention_occurrences.create!(person_id: ref["person_id"], field: ref["field"], start: ref["start"], finish: ref["end"], text: ref["text"])
      end
      return if is_a?(Message) # Chat publishes one combined FYI/mention event in after_create.
      recipient_ids = mentionable_people.where(user_id: mention_studio.memberships.select(:user_id)).where(id: refs.map { |ref| ref["person_id"] }).pluck(:user_id).compact.uniq
      new_recipient_ids = recipient_ids - Person.where(id: old_ids).pluck(:user_id)
      guest_ids = mention_guests.where(person_id: refs.map { |ref| ref["person_id"] } - old_ids).where.not(person_id: mention_studio.people.where(user_id: recipient_ids).select(:id)).pluck(:id)
      key = "#{self.class.name}:#{self.id}:#{SecureRandom.uuid}"
      guest_ids.each do |guest_id|
        publish_mention(key, engagement_id: guest_id)
      end
      new_recipient_ids.each do |user_id|
        publish_mention(key, user_id: user_id)
      end
    end
end
