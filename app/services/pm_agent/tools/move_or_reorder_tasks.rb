class PmAgent::Tools::MoveOrReorderTasks < PmAgent::Tools::Base
  describe "Move or reorder tasks, or shift dates. For a phase-wide shift, supply phase_id and all its versioned tasks.",
    { project_id: ID, action: choice("move", "shift"), phase_id: nullable(ID), before_id: ID, days: { type: "integer" },
      tasks: list(object({ task_id: ID, lock_version: VERSION }, %i[task_id lock_version])) }, %i[project_id action tasks]

  def call
    project.lock!
    tasks = args[:tasks].map do |row|
      task = lookup(project.tasks.lock, row[:task_id])
      check_version!(task, row[:lock_version])
      task
    end
    raise RetryableError, "Each task may appear once" unless tasks.map(&:id).uniq.size == tasks.size
    phase = lookup(project.phases, args[:phase_id]) if args[:phase_id]
    if args[:action] == "shift"
      if phase && project.tasks.where(phase: phase).ids.sort != tasks.map(&:id).sort
        raise RetryableError, "Refresh the phase and supply its current tasks"
      end
      tasks.each do |task|
        raise RetryableError, "Each shifted task needs a target date" unless task.target_on
        task.target_on += args.fetch(:days)
        validate!(task)
      end
      if tasks.size > 10
        confirmation("Shift #{tasks.size} tasks by #{args[:days]} days", { tasks: tasks.map { |task| item(task).merge(target_on: task.target_on) } })
      end
      tasks.each(&:save!)
    else
      before = lookup(project.tasks, args[:before_id]) if args[:before_id]
      raise RetryableError, "Choose a destination outside the moved set" if tasks.include?(before)
      tasks.each do |task|
        # move_to! renumbers siblings and can advance the next item's revision.
        task.reload
        task.move_to!(phase: args.key?(:phase_id) ? phase : task.phase, before_id: before&.id, version: task.lock_version)
      end
      tasks.each(&:reload)
    end
    result(tasks)
  end
end
