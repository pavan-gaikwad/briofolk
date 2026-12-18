class PmAgent::Tools::RecordDecision < PmAgent::Tools::Base
  describe "Record a durable internal project decision", { project_id: ID, statement: STRING }, %i[project_id statement]

  def call = result(project.decisions.create!(user: user, statement: args[:statement]))
end
