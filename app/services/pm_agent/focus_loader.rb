class PmAgent::FocusLoader
  def self.call(context)
    project_id, task_id, post_id = context.focus.values_at("project_id", "task_id", "board_post_id")
    return if [ project_id, task_id, post_id ].all?(&:blank?)

    projects = context.visible_projects
    project = context.find_project!(project_id) if project_id.present?
    if task_id.present?
      task = Task.locate_public(project ? project.tasks : Task.where(project: projects), task_id)
      return unless task
      project ||= task.project
    end
    if post_id.present?
      post = BoardPost.locate_public(project ? project.board_posts : BoardPost.where(project: projects), post_id)
      return unless post
      project ||= post.project
    end
    { project: project.slice(:public_id, :lock_version, :title, :status),
      task: task && task.slice(:public_id, :lock_version, :title, :status, :visible_to_clients).merge(
        phase: task.phase&.slice(:public_id, :title, :lock_version),
        subtasks: task.subtasks.map { |sub| sub.slice(:id, :title, :done) }),
      board_post: post&.slice(:public_id, :lock_version, :title, :visible_to_clients),
      assignable_people: project.assignable_people.map { |person| person.slice(:public_id, :name) } }.compact
  rescue PmAgent::Errors::TerminalError
    nil
  end
end
