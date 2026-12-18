class PmAgent::Tools::CompleteOrReopenTasks < PmAgent::Tools::Base
  describe "Complete, reopen or change the status of tasks", { project_id: ID, tasks: list(object(
    { task_id: ID, lock_version: VERSION, status: choice(*Task::STATUSES) }, %i[task_id lock_version status])) }, %i[project_id tasks]

  def call
    tasks = args[:tasks].map do |row|
      task = lookup(project.tasks, row[:task_id])
      check_version!(task, row[:lock_version])
      task.update!(status: row[:status], plan_actor: user)
      task
    end
    result(tasks)
  end
end
