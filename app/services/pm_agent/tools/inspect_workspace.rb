class PmAgent::Tools::InspectWorkspace < PmAgent::Tools::Base
  describe "Inspect active projects and triage, or search workspace by query", { query: STRING }

  def call
    if args[:query].present?
      search = StudioSearch.new(studio, args[:query], viewer: user)
      raise RetryableError, "Search query exceeds 200 characters" if search.invalid?
      groups = search.groups(keys: %w[projects tasks decisions board_posts])
      return { results: groups.to_h { |g| [ g.key, g.records.map { |r| item(r) } ] }, mutated: false }
    end
    groups = StudioNow.new(studio, viewer: user, include_money: false).groups.slice(:reviews, :attention, :upcoming, :activity)
    { projects: context.visible_projects.where(status: "active").map { |p| item(p) },
      groups: groups.transform_values { |rows| rows.first(StudioNow::LIMIT).map { |row| item(row[:item]).merge(reasons: row[:reasons]) } },
      mutated: false }
  end
end
