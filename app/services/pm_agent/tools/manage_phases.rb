class PmAgent::Tools::ManagePhases < PmAgent::Tools::Base
  describe "Create, rename, reorder or update phases, status and target dates",
    { project_id: ID, phase_id: ID, lock_version: VERSION, title: STRING, position: VERSION,
      starts_on: nullable(STRING), target_on: nullable(STRING), status: choice(*Phase::STATUSES) }, %i[project_id]

  def call
    phase = args[:phase_id] ? lookup(project.phases, args[:phase_id]) : project.phases.build
    check_version!(phase, args[:lock_version]) if phase.persisted?
    phase.update!(args.slice(:title, :status, :starts_on, :target_on, :position).merge(plan_actor: user))
    result(phase)
  end
end
