class PmAgent::Tools::ManageSubtasks < PmAgent::Tools::Base
  describe "Add, toggle, rename, reorder or delete checklist subtasks using the project lock_version",
    { project_id: ID, task_id: ID, subtask_id: ID, lock_version: VERSION,
      action: choice("add", "toggle", "rename", "reorder", "delete"), title: STRING, done: BOOL,
      direction: choice("up", "down") }, %i[project_id task_id lock_version action]

  def call
    project.lock!
    check_version!(project, args[:lock_version])
    task = lookup(project.tasks, args[:task_id])
    scope = task.subtasks
    subtask = args[:action] == "add" ? scope.build : scope.find_by!(id: Integer(args.fetch(:subtask_id).to_s, 10, exception: false))
    case args[:action]
    when "add" then subtask.update!(title: args.fetch(:title), position: (scope.maximum(:position) || -1) + 1)
    when "toggle" then subtask.update!(done: args.fetch(:done, !subtask.done?))
    when "rename" then subtask.update!(title: args.fetch(:title))
    when "reorder" then subtask.move!(direction: args.fetch(:direction))
    when "delete"
      confirmation("Delete #{subtask.title} from #{task.title}", { task: item(task), subtask_id: subtask.id })
      subtask.destroy!
    end
    project.touch
    result(task).merge(subtask_id: subtask.id, project_lock_version: project.lock_version)
  end
end
