# @impl STUDIO_NOW.attention
# @impl STUDIO_NOW.calendar
# @impl STUDIO_CLIENTS.ui
class StudioNow
  LIMIT = 20
  GROUPS = { reviews: "Ready for review", attention: "Blocked or overdue", upcoming: "Coming up", activity: "Active work", sessions: "Upcoming sessions", money: "Money due" }.freeze
  attr_reader :today, :groups

  def initialize(studio, project: nil, viewer: nil, include_money: true)
    @today = studio.today
    @visible_ids = studio.projects.visible_to(viewer).pluck(:id).to_set if viewer
    @groups = GROUPS.keys.index_with { [] }
    # ponytail: load one studio's work/ledger; use paginated SQL projections when studios reach thousands of records.
    work = WorkDependency.work_in(studio)
    by_key = work.index_by { |item| WorkDependency.key(item) }
    links = WorkDependency.active.where(studio_id: studio.id).to_a.group_by { |edge| [ edge.dependent_type, edge.dependent_id ] }
    clients = DeliverableShare.joins(engagement: :project).where(projects: { studio_id: studio.id }, engagements: { kind: "client", closed_at: nil }).includes(engagement: :person).to_a.group_by(&:deliverable_id)
    work.each do |item|
      next if @visible_ids && !@visible_ids.include?(item.project_id)
      next if project && item.project_id != project.id
      next if %w[complete archived].include?(item.project.status) || WorkDependency.complete?(item)
      blockers = links.fetch(WorkDependency.key(item), []).filter_map do |edge|
        prerequisite = by_key[[ edge.prerequisite_type, edge.prerequisite_id ]]
        next unless prerequisite
        next if @visible_ids && !@visible_ids.include?(prerequisite.project_id)
        prerequisite unless WorkDependency.complete?(prerequisite)
      end
      reasons = []
      review = item.is_a?(Deliverable) && item.status == "submitted"
      if review
        people = clients.fetch(item.id, []).filter_map { |share| share.engagement.person.name if share.engagement.live? }.uniq
        reasons << (people.any? ? "Awaiting review · Shared with reviewers: #{people.join(', ')}" : "Awaiting review")
      end
      reasons << "Waiting on #{blockers.map(&:title).join(', ')}" if blockers.any?
      overdue = item.target_on && item.target_on < today
      reasons << "Target overdue · #{item.target_on.to_fs(:long)}" if overdue
      upcoming = [ item.target_on, (item.starts_on if item.is_a?(Phase)) ].compact.select { |date| (today..today + 7).cover?(date) }.min
      reasons << "Planned · #{upcoming.to_fs(:long)}" if upcoming
      active = (item.is_a?(Phase) && %w[active waiting].include?(item.status)) || (item.is_a?(Task) && item.status == "in_progress")
      reasons << "Actual state · #{item.status.humanize}" if active
      category = if review then :reviews
      elsif blockers.any? || overdue then :attention
      elsif upcoming then :upcoming
      elsif active then :activity
      end
      add(category, item, reasons, item.target_on || upcoming) if category
    end
    projects = studio.projects
    projects = projects.where(id: @visible_ids.to_a) if @visible_ids
    projects = projects.where(id: project.id) if project
    Engagement.for_projects(projects.where.not(status: %w[complete archived]).select(:id)).where(closed_at: nil, starts_on: today..today + 7).includes(:person, :project).each do |engagement|
      next unless engagement.live? && engagement.session_details.present?
      add(:sessions, engagement, [ "#{engagement.person.name} · #{engagement.session_details}" ], engagement.starts_on)
    end
    if include_money
      MoneyEntry.where(project_id: projects.select(:id)).where("due_on <= ?", today).includes(:project, :engagement, :settlements).each do |entry|
        next unless entry.outstanding.positive?
        add(:money, entry, [ entry.direction == "cost" ? "Payment due" : "Income expected" ], entry.due_on)
      end
    end
    @groups.each_value { |rows| rows.sort_by! { |row| [ row[:date] || today + 8, row[:item].project.title, row[:title] ] } }
  end

  private
    def add(category, item, reasons, date)
      @groups[category] << { item: item, title: item.is_a?(Engagement) ? item.role : item.title, reasons: reasons, date: date }
    end
end
