class PmAgent::Tools::InspectProject < PmAgent::Tools::Base
  describe "Inspect project work, filter tasks by phase, status, assignee or overdue date",
    { project_id: ID, phase_id: ID, status: choice(*Task::STATUSES), assignee_id: ID, overdue: BOOL }, %i[project_id]

  def call
    tasks = project.tasks.includes(:subtasks, :phase, :assignee)
    tasks = tasks.where(status: args[:status]) if args[:status]
    tasks = tasks.where(phase: lookup(project.phases, args[:phase_id])) if args[:phase_id]
    tasks = tasks.where(assignee: lookup(project.assignable_people, args[:assignee_id])) if args[:assignee_id]
    tasks = tasks.unfinished.where(target_on: ...studio.today) if args[:overdue]
    counts = project.tasks.reorder(nil).group(:phase_id).count
    { project: item(project).merge(mission: project.mission, status: project.status),
      phases: project.phases.map { |p| item(p).merge(status: p.status, target_on: p.target_on, task_count: counts.fetch(p.id, 0)) },
      tasks: tasks.map { |t| item(t).merge(status: t.status, target_on: t.target_on, description: t.description,
        phase_id: t.phase&.public_id, assignee_id: t.assignee&.public_id, visible_to_clients: t.visible_to_clients?,
        subtasks: t.subtasks.map { |s| s.slice(:id, :title, :done, :position).merge(lock_version: project.lock_version) }) },
      assignable_people: project.assignable_people.map { |p| item(p) },
      milestones: project.milestones.map { |m| item(m).merge(target_on: m.target_on) },
      deliverables: project.deliverables.map { |d| item(d).merge(status: d.status, target_on: d.target_on) },
      decisions: project.decisions.order(created_at: :desc).limit(10).map { |d| item(d) },
      board_posts: project.board_posts.ordered.limit(10).map { |p| item(p) }, mutated: false }
  end
end
