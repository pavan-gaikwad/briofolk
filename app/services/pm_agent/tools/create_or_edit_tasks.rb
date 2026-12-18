class PmAgent::Tools::CreateOrEditTasks < PmAgent::Tools::Base
  TASK = object({ task_id: ID, lock_version: VERSION, title: STRING, description: STRING,
    status: choice(*Task::STATUSES), phase_id: nullable(ID), assignee_id: nullable(ID),
    target_on: nullable(STRING), visible_to_clients: BOOL, subtasks: list(STRING) })
  describe "Create or edit tasks, assign people, add checklists or reschedule dates",
    { project_id: ID, tasks: list(TASK) }, %i[project_id tasks]

  def call
    tasks = args[:tasks].map { |row| prepare(row) }
    creates, edits = tasks.partition(&:new_record?)
    raise RetryableError, "Create at most ten tasks" if creates.size > 10
    raise RetryableError, "Each task may appear once" unless edits.map(&:id).uniq.size == edits.size
    if creates.any?(&:visible_to_clients?) || edits.size > 10
      shared = creates.count(&:visible_to_clients?)
      summary = "Apply changes to #{tasks.size} tasks in #{project.title}"
      summary += ", including #{shared} new client-visible tasks" if shared.positive?
      confirmation(summary, { tasks: args[:tasks], labels: tasks.map(&:title) })
    end
    tasks.each(&:save!)
    result(tasks)
  end

  private
    def prepare(row)
      task = if row.key?(:task_id)
        existing = lookup(project.tasks, row[:task_id])
        check_version!(existing, row[:lock_version])
        raise RetryableError, "Client visibility is fixed at creation" if row.key?(:visible_to_clients)
        raise RetryableError, "Use manage_subtasks for existing tasks" if row.key?(:subtasks)
        existing
      else
        project.tasks.build
      end
      task.assign_attributes(row.slice(:title, :description, :target_on, :status, :visible_to_clients))
      task.phase = lookup(project.phases, row[:phase_id]) if row[:phase_id]
      task.phase = nil if row.key?(:phase_id) && row[:phase_id].nil?
      if row.key?(:assignee_id)
        assignee = Person.locate_public(project.assignable_people, row[:assignee_id]) if row[:assignee_id]
        raise RetryableError, "Choose an assignable person" if row[:assignee_id] && !assignee
        task.assignee = assignee
      end
      Array(row[:subtasks]).each_with_index { |title, i| task.subtasks.build(title: title, position: i) }
      validate!(task)
    end
end
