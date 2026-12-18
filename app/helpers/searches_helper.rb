# @impl WORKSPACE_SEARCH.query
module SearchesHelper
  SEARCH_LABELS = {
    "projects" => [ "Projects", "folders" ],
    "tasks" => [ "Tasks", "list-check" ],
    "clients" => [ "Clients", "users" ],
    "people" => [ "People", "user" ],
    "conversations" => [ "Conversations", "messages" ],
    "comments" => [ "Comments", "message-circle" ],
    "decisions" => [ "Decisions", "list-check" ],
    "board_posts" => [ "Message board", "megaphone" ],
    "files" => [ "Files", "file-text" ]
  }.freeze

  def search_group_label(key)
    SEARCH_LABELS.fetch(key).first
  end

  def search_group_icon(key)
    SEARCH_LABELS.fetch(key).last
  end

  def search_hit(record)
    case record
    when Project
      [ record.title, studio_project_path(@studio, record), nil ]
    when Task
      [ record.title, studio_project_task_path(@studio, record.project, record), record.project.title ]
    when Client
      [ record.name, studio_client_path(@studio, record), ("Archived" if record.archived?) ]
    when Person
      [ record.studio_name, studio_person_path(@studio, record), record.studio_email ]
    when Conversation
      [ record.title, studio_project_conversation_path(@studio, record.project, record), record.project.title ]
    when Comment
      [ record.body.truncate(80), item_comments_path(record.commentable), record.subject_label.to_s.truncate(40) ]
    when BoardPost
      [ record.title, studio_project_board_post_path(@studio, record.project, record), record.project.title ]
    when Decision
      [ record.statement, studio_project_decision_path(@studio, record.project, record), record.project.title ]
    when Artifact
      [ record.label, search_artifact_path(record), record.project.title ]
    end
  end

  def search_artifact_path(artifact)
    project = artifact.project
    case artifact.owner
    when BoardPost
      studio_project_board_post_path(@studio, project, artifact.owner)
    when Task
      studio_project_task_path(@studio, project, artifact.owner)
    when Message
      studio_project_conversation_path(@studio, project, artifact.owner.conversation)
    else
      studio_project_artifacts_path(@studio, project)
    end
  end
end
