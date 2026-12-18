# @impl STUDIO_NOW.attention
class StudioActivity
  Event = Data.define(:project, :title, :at, :key, :author, :excerpt, :comment)

  def self.for(studio, project: nil, visible_to: nil)
    scope = studio.projects
    scope = scope.visible_to(visible_to) if visible_to
    scope = scope.where(id: project.id) if project
    projects = scope.index_by(&:id)
    events = projects.values.map { |project| Event.new(project, "Project created", project.created_at, "Project:#{project.id}", nil, nil, nil) }
    sources = {
      Comment.where(project_id: projects.keys).includes(:commentable, engagement: :person) => ->(record) { [ record.project_id, "Comment on #{record.subject_label}" ] },
      PlanChange.where(project_id: projects.keys).includes(:subject) => ->(record) { [ record.project_id, "#{record.subject.try(:title) || 'Project'}: #{record.field == 'starts_on' ? 'start date' : 'target date'} #{record.to_date ? "set to #{record.to_date.strftime('%d %b %Y')}" : 'removed'}" ] },
      ImpactNote.where(project_id: projects.keys) => ->(record) { [ record.project_id, "Impact note: #{record.body}" ] },
      BoardPost.where(project_id: projects.keys) => ->(record) { [ record.project_id, "Message board: #{record.title}" ] },
      Decision.where(project_id: projects.keys) => ->(record) { [ record.project_id, "Decision: #{record.statement}" ] },
      Message.joins(:conversation).where(conversations: { project_id: projects.keys }).includes(:conversation) => ->(record) { [ record.conversation.project_id, "Message in #{record.conversation.title}" ] },
      Submission.joins(:deliverable).where(deliverables: { project_id: projects.keys }).includes(:deliverable) => ->(record) { [ record.deliverable.project_id, "Submitted #{record.deliverable.title} for review" ] },
      MoneyChange.joins(:money_entry).where(money_entries: { project_id: projects.keys }).includes(:money_entry) => ->(record) { [ record.money_entry.project_id, "Money: #{record.note.presence || 'Record updated'}" ] },
      Settlement.joins(:money_entry).where(money_entries: { project_id: projects.keys }).includes(:money_entry) => ->(record) { [ record.money_entry.project_id, "Payment recorded" ] }
    }
    sources.each do |records, describe|
      records.includes(:user).each do |record|
        project_id, title = describe.call(record)
        author = record.user&.name_in(studio)
        author ||= record.engagement&.person&.name if record.respond_to?(:engagement)
        excerpt = record.body if record.is_a?(Message) || record.is_a?(Submission) || record.is_a?(Comment)
        excerpt = record.body.truncate(200) if record.is_a?(BoardPost)
        events << Event.new(projects.fetch(project_id), title, record.created_at, "#{record.class}:#{record.id}", author, excerpt, (record if record.is_a?(Comment)))
      end
    end
    # ponytail: loads one studio's history; use a paginated SQL union when histories reach thousands of events.
    events.sort_by { |event| [ event.at, event.key ] }.reverse
  end
end
