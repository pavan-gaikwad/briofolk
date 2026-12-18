class PmAgent::Tools::DeleteOrArchiveWork < PmAgent::Tools::Base
  describe "Delete a task or editable board post, or archive or complete a project",
    { project_id: ID, kind: choice("task", "board_post", "project"), id: ID, lock_version: VERSION,
      status: choice("archived", "complete") }, %i[project_id kind lock_version]

  def call
    record = case args[:kind]
    when "task" then lookup(project.tasks, args.fetch(:id))
    when "board_post" then lookup(project.board_posts, args.fetch(:id))
    when "project" then project
    end
    raise TerminalError if record.is_a?(BoardPost) && !record.editable_by?(user)
    check_version!(record, args[:lock_version])
    action = record == project ? args.fetch(:status) : "delete"
    confirmation("#{action.capitalize} #{record.public_label}", { target: item(record), kind: args[:kind] })
    case record
    when Task then record.update!(deleted_at: Time.current, plan_actor: user)
    when BoardPost then record.destroy!
    when Project then record.update!(status: action, plan_actor: user)
    end
    link = item(record)
    link[:url] = studio_project_path(studio, project) if action == "delete"
    { items: [ link ], mutated: true }
  end
end
