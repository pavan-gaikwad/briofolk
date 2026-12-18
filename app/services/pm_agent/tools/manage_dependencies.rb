class PmAgent::Tools::ManageDependencies < PmAgent::Tools::Base
  ENDPOINT = object({ kind: choice(*WorkDependency::KINDS.keys), id: ID, project_id: ID }, %i[kind id])
  describe "List, add or remove dependencies between visible work items. Supply the dependent project and its lock_version for removal.",
    { project_id: ID, action: choice("list", "add", "remove"), prerequisite: ENDPOINT, dependent: ENDPOINT,
      explanation: STRING, id: ID, lock_version: VERSION }, %i[project_id action]

  def call
    edges = WorkDependency.active.where(studio_id: studio.id)
    case args[:action]
    when "list"
      rows = edges.includes(:prerequisite, :dependent).filter_map do |edge|
        next unless edge.dependent.project_id == project.id || edge.prerequisite.project_id == project.id
        next unless [ edge.dependent.project_id, edge.prerequisite.project_id ].all? { |id| visible_ids.include?(id) }
        describe_edge(edge)
      end
      { items: rows, mutated: false }
    when "add"
      source = endpoint(args.fetch(:prerequisite))
      target = endpoint(args.fetch(:dependent))
      raise TerminalError unless target.project_id == project.id
      edge = edges.create!(prerequisite: source, dependent: target, user: user, explanation: args[:explanation])
      { items: [ describe_edge(edge) ], mutated: true }
    when "remove"
      edge = lookup(edges, args.fetch(:id))
      raise TerminalError unless edge.dependent.project_id == project.id && visible_ids.include?(edge.prerequisite.project_id)
      project.lock!
      check_version!(project, args[:lock_version])
      edge.remove!(actor: user)
      project.touch
      { items: [ describe_edge(edge) ], mutated: true }
    end
  end

  private
    def visible_ids = @visible_ids ||= context.visible_projects.pluck(:id).to_set

    def endpoint(spec)
      parent = spec[:project_id] ? context.find_project!(spec[:project_id]) : project
      lookup(parent.public_send(spec[:kind]), spec[:id])
    end

    def describe_edge(edge)
      item(edge).merge(label: "#{edge.prerequisite.title} → #{edge.dependent.title}",
        lock_version: edge.dependent.project.reload.lock_version,
        prerequisite: item(edge.prerequisite), dependent: item(edge.dependent))
    end
end
