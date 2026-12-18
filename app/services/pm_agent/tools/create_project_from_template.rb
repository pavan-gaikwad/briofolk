class PmAgent::Tools::CreateProjectFromTemplate < PmAgent::Tools::Base
  describe "List templates or instantiate a project from a template with optional phases and client",
    { action: choice("list", "create"), template_id: ID, client_id: ID, title: STRING, phases: list(STRING) }, %i[action]

  def call
    templates = Template.available_to(studio)
    return result(templates.to_a, mutated: false) if args[:action] == "list"
    template = lookup(templates, args.fetch(:template_id))
    client = lookup(studio.clients, args[:client_id]) if args[:client_id]
    created = template.instantiate(studio: studio, actor: user, attributes: { title: args.fetch(:title), client: client },
      phase_names: args.fetch(:phases, template.structure.fetch("phases")).join("\n"))
    raise RetryableError, "Invalid project or template" unless created.persisted? && created.errors.empty?
    result(created)
  end
end
