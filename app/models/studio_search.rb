# @impl WORKSPACE_SEARCH.query
class StudioSearch
  LIMIT = 20
  GROUPS = %w[projects tasks clients people conversations comments decisions board_posts files].freeze
  Group = Data.define(:key, :records, :remaining)

  def initialize(studio, query, viewer: nil)
    @studio = studio
    @query = query.to_s
    @viewer = viewer
  end

  attr_reader :query

  def blank?
    query.strip.empty?
  end

  def invalid?
    query.length > 200
  end

  def groups(keys: GROUPS)
    return [] if blank? || invalid?
    (GROUPS & keys).filter_map { |key| group_for(key) }
  end

  private
    def group_for(key)
      records, remaining = send(key)
      return if records.empty?
      Group.new(key: key, records: records, remaining: remaining)
    end

    def projects
      limited visible_projects.where("title ILIKE :q OR COALESCE(mission, '') ILIKE :q", q: pattern)
    end

    def tasks
      limited Task.where(project_id: project_ids).where("title ILIKE :q OR description ILIKE :q", q: pattern)
    end

    def clients
      limited @studio.clients.where("name ILIKE :q OR COALESCE(notes, '') ILIKE :q", q: pattern)
    end

    def people
      needle = query.strip.downcase
      matched = @studio.people.includes(user: :memberships).select { |person| person_matches?(person, needle) }
      matched.sort_by! { |person| [ -person.updated_at.to_f, -person.id ] }
      [ matched.first(LIMIT), [ matched.size - LIMIT, 0 ].max ]
    end

    def conversations
      limited Conversation.where(project_id: project_ids).where(
        "title ILIKE :q OR id IN (SELECT conversation_id FROM messages WHERE body ILIKE :q)", q: pattern
      )
    end

    def comments
      limited Comment.where(project_id: project_ids).where("body ILIKE ?", pattern)
    end

    def board_posts
      limited BoardPost.where(project_id: project_ids).where("title ILIKE :q OR body ILIKE :q", q: pattern)
    end

    def decisions
      limited Decision.where(project_id: project_ids).where("statement ILIKE ?", pattern)
    end

    def files
      limited studio_artifacts.where(
        "artifacts.url ILIKE :q OR artifacts.id IN (" \
          "SELECT active_storage_attachments.record_id FROM active_storage_attachments " \
          "INNER JOIN active_storage_blobs ON active_storage_blobs.id = active_storage_attachments.blob_id " \
          "WHERE active_storage_attachments.record_type = 'Artifact' AND active_storage_attachments.name = 'file' " \
          "AND active_storage_blobs.filename ILIKE :q)",
        q: pattern
      )
    end

    def limited(relation)
      ordered = relation.order(updated_at: :desc, id: :desc)
      records = ordered.limit(LIMIT).to_a
      remaining = records.size < LIMIT ? 0 : ordered.offset(LIMIT).count
      [ records, remaining ]
    end

    def person_matches?(person, needle)
      person.studio_name.to_s.downcase.include?(needle) || person.studio_email.to_s.downcase.include?(needle)
    end

    def pattern
      "%#{ActiveRecord::Base.sanitize_sql_like(query.strip)}%"
    end

    def project_ids
      visible_projects.select(:id)
    end

    def visible_projects
      @viewer ? @studio.projects.visible_to(@viewer) : @studio.projects
    end

    def studio_artifacts
      ids = project_ids
      task_ids = Task.where(project_id: ids).select(:id)
      message_ids = Message.where(conversation_id: Conversation.where(project_id: ids).select(:id)).select(:id)
      Artifact.where(owner_type: "Project", owner_id: ids)
        .or(Artifact.where(owner_type: "BoardPost", owner_id: BoardPost.where(project_id: ids).select(:id)))
        .or(Artifact.where(owner_type: "Task", owner_id: task_ids))
        .or(Artifact.where(owner_type: "Message", owner_id: message_ids))
    end
end
