# @impl GUEST_COLLABORATION.conversations
# @impl COLLABORATIVE_MENTIONS.identity
# @impl PRIVATE_PROJECTS.access
class StudioMessagesController < ApplicationController
  include StudioAccess

  ThreadItem = Data.define(:kind, :title, :project, :author, :excerpt, :at, :path, :unread, :badge, :notification, :client_author)

  def index
    @filter = %w[all mentions chats].include?(params[:filter]) ? params[:filter] : "all"
    @projects = @studio.projects.visible_to(Current.user).index_by(&:id)
    @mention_count = Notification.for_member(@studio, Current.user).mentions.unread.count
    @threads = case @filter
    when "mentions" then load_mention_threads
    when "chats" then load_chat_threads(include_empty_projects: true)
    else (load_chat_threads(include_empty_projects: false) + load_comment_threads).sort_by { |item| item.at }.reverse
    end
  end

  private
    def load_mention_threads
      Notification.for_member(@studio, Current.user).mentions.includes(:source).order(id: :desc).limit(60).filter_map do |notification|
        source = notification.source
        project = notification.linked_project
        next unless source && project && @projects.key?(project.id)
        excerpt = if source.respond_to?(:body) && source.body.present?
          source.body
        elsif source.respond_to?(:mention_fields)
          source.mention_fields.map { |field| source.mention_text(field) }.reject(&:blank?).join(" · ")
        end
        author = source.respond_to?(:author_name) ? source.author_name : source.try(:user)&.name_in(@studio)
        ThreadItem.new(
          kind: "mention", client_author: source.is_a?(Comment) && source.engagement_id.present?,
          title: notification.context_label.to_s.sub(/\A#{Regexp.escape(project.title)} · /, "").presence || notification.label,
          project: project,
          author: author,
          excerpt: excerpt.to_s.squish.presence || notification.label,
          at: notification.created_at,
          path: notification.destination,
          unread: notification.read_at.nil?,
          badge: "@Mention",
          notification: notification
        )
      end
    end

    def load_chat_threads(include_empty_projects:)
      conversations = Conversation.where(project_id: @projects.keys).includes(engagement: :person).to_a
      conv_ids = conversations.map(&:id)
      latest_by_conv = {}
      if conv_ids.any?
        Message.where(conversation_id: conv_ids).includes(:user, :artifacts, engagement: :person).order(id: :desc).each do |message|
          latest_by_conv[message.conversation_id] ||= message
        end
      end
      unread_conv_ids = Notification.for_member(@studio, Current.user).unread.where(source_type: "Message").includes(:source).filter_map { |n| n.source&.conversation_id }.to_set
      covered_chat_projects = Set.new
      items = conversations.filter_map do |conversation|
        project = @projects[conversation.project_id]
        next unless project
        covered_chat_projects << project.id if conversation.project_chat?
        latest = latest_by_conv[conversation.id]
        next if latest.nil? && conversation.project_chat? && !include_empty_projects
        snippet = if latest
          latest.body.presence || (latest.artifacts.any? ? "Shared #{latest.artifacts.first.label}" : "New message")
        else
          "Start the project conversation"
        end
        path = if conversation.project_chat?
          studio_project_conversations_path(@studio, project, anchor: (latest ? "message-#{latest.id}" : nil))
        else
          studio_project_conversation_path(@studio, project, conversation, anchor: (latest ? "message-#{latest.id}" : nil))
        end
        ThreadItem.new(
          kind: "chat", client_author: false,
          title: conversation.project_chat? ? "Project chat" : conversation.title,
          project: project,
          author: latest&.author_name,
          excerpt: snippet.to_s.squish,
          at: latest&.created_at || conversation.updated_at,
          path: path,
          unread: unread_conv_ids.include?(conversation.id),
          badge: conversation.project_chat? ? "Chat" : (conversation.engagement ? "Guest" : "Core"),
          notification: nil
        )
      end
      if include_empty_projects
        @projects.each_value do |project|
          next if covered_chat_projects.include?(project.id)
          items << ThreadItem.new(
            kind: "chat", client_author: false,
            title: "Project chat",
            project: project,
            author: nil,
            excerpt: "Start the project conversation",
            at: project.updated_at,
            path: studio_project_conversations_path(@studio, project),
            unread: false,
            badge: "Chat",
            notification: nil
          )
        end
      end
      items.sort_by(&:at).reverse
    end

    def load_comment_threads
      return [] if @projects.empty?
      comments = Comment.where(project_id: @projects.keys).includes(:user, :commentable, engagement: :person).order(id: :desc).limit(300)
      latest_by_subject = {}
      comments.each do |comment|
        key = [ comment.commentable_type, comment.commentable_id ]
        latest_by_subject[key] ||= comment
      end
      task_ids = latest_by_subject.keys.filter_map { |(type, id)| id if type == "Task" }
      reads = task_ids.any? ? TaskRead.where(user: Current.user, task_id: task_ids).index_by(&:task_id) : {}
      latest_by_subject.values.filter_map do |comment|
        project = @projects[comment.project_id]
        subject = comment.commentable
        next unless project && subject
        next if subject.is_a?(Task) && subject.deleted_at?
        path = if subject.is_a?(BoardPost)
          studio_project_board_post_path(@studio, project, subject, anchor: "comment-#{comment.id}")
        elsif subject.is_a?(Decision)
          studio_project_decision_path(@studio, project, subject, anchor: "comment-#{comment.id}")
        else
          param_key = subject.is_a?(Task) ? :task_id : :artifact_id
          studio_project_comments_path(@studio, project, **{ param_key => subject.to_param }, anchor: "comment-#{comment.id}")
        end
        unread = if subject.is_a?(Task)
          read = reads[subject.id]
          comment.user_id != Current.user.id && (read.nil? || comment.created_at > read.last_read_at)
        else
          false
        end
        ThreadItem.new(
          kind: "comment", client_author: comment.engagement_id.present?,
          title: comment.subject_label,
          project: project,
          author: comment.author_name,
          excerpt: comment.body.to_s.squish,
          at: comment.created_at,
          path: path,
          unread: unread,
          badge: subject.model_name.human,
          notification: nil
        )
      end
    end
end
