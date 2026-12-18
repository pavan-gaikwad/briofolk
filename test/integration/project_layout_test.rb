require "test_helper"

# @covers PROJECT_WORK.layout
# @covers REUSABLE_WORK.layout
class ProjectLayoutTest < ActionDispatch::IntegrationTest
  setup do
    @studio = Studio.create!(name: "Layout studio")
    @studio.memberships.create!(user: users(:one))
    @project = @studio.projects.create!(title: "Release", mission: "Private mission", budget_amount: 1234)
    sign_in_as users(:one)
  end

  test "defaults preserve primary tabs and home cards" do
    get studio_project_path(@studio, @project)
    assert_response :success
    assert_select "nav[aria-label='Project sections'] a", count: 8
    assert_select ".project-overview > [data-layout-card]", count: 5
    assert_select ".project-tabs-more", count: 1
    assert_select ".overview-money, .overview-decisions", count: 0
    assert_equal %w[home tasks board conversations files], @project.layout["tabs"].select { |row| row["visible"] }.map { |row| row["key"] }
    assert_equal %w[tasks conversations files overdue activity], @project.layout["cards"].select { |row| row["visible"] }.map { |row| row["key"] }
  end

  test "reordered hidden sections retain records and direct access with More" do
    task = @project.tasks.create!(title: "Retain this")
    layout = Project.default_layout
    layout["tabs"][1..] = layout["tabs"][1..].reverse
    layout["tabs"].find { |row| row["key"] == "tasks" }["visible"] = false
    patch layout_studio_project_path(@studio, @project), params: { layout: layout }, as: :json
    assert_response :success
    assert_equal layout, @project.reload.layout
    get studio_project_path(@studio, @project)
    assert_select ".project-tabs > a", text: "Tasks", count: 0
    assert_select ".project-tabs-more a", text: "Tasks"
    assert_equal %w[Home Files\ and\ links Conversations Message\ board], css_select(".project-tabs > a").map { |link| link.text.strip }
    get work_studio_project_path(@studio, @project)
    assert_response :success
    assert_select ".project-tabs-more[open] a[aria-current='page']", text: "Tasks"
    assert task.reload.persisted?
  end

  test "persisted legacy project and template layouts gain the board without rewriting preferences" do
    legacy = Project.default_layout
    legacy["tabs"].reject! { |row| row["key"] == "board" }
    legacy["tabs"].last["visible"] = true
    @project.update!(context: { "layout" => legacy })
    template = Template.capture(@project)
    template.save!
    assert_equal legacy, template.reload.structure["layout"]
    post studio_projects_path(@studio), params: { template_id: template.id, project: { title: "Inherited" } }
    assert_response :redirect
    [ @project.reload, @studio.projects.find_by!(title: "Inherited") ].each do |project|
      assert_predicate project, :valid?
      assert_equal legacy, project.context["layout"]
      get studio_project_path(@studio, project)
      assert_select ".project-tabs > a", text: "Message board"
      assert_select ".project-tabs > a", text: "People"
      assert_select "#project-customize [aria-label='Show tab Message board'][checked]"
      assert_equal legacy, project.reload.context["layout"]
    end
  end

  test "cards support order visibility widths and optional summaries" do
    layout = Project.default_layout
    layout["cards"].reverse!
    layout["cards"].each do |card|
      card["visible"] = !%w[overdue conversations activity subprojects].include?(card["key"])
      card["span"] = "full" if card["key"] == "tasks"
    end
    patch layout_studio_project_path(@studio, @project), params: { layout: layout }, as: :json
    assert_response :success
    get studio_project_path(@studio, @project)
    assert_response :success
    assert_select ".overview-money", text: /Committed costs/
    assert_select ".overview-decisions", text: /0 active decisions/
    assert_select "#tasks[data-layout-span='full']"
    assert_select "#overdue, .overview-conversations, .project-activity", count: 0
    assert_equal %w[decisions money mission people files tasks], css_select(".project-overview > [data-layout-card]").map { |card| card["data-layout-card"] }
    patch layout_studio_project_path(@studio, @project), params: { reset: "true" }, as: :json
    assert_response :success
    assert_not @project.reload.context.key?("layout")
  end

  test "reject malformed forged or unpinned layouts at both model boundaries" do
    invalid = [ nil, [], {}, Project.default_layout.merge("private" => "leak") ]
    [ [ "tabs", 0, "visible", false ], [ "tabs", 1, "key", "admin" ], [ "cards", 1, "span", "half" ], [ "cards", 1, "visible", "true" ], [ "cards", 1, "private", "leak" ] ].each do |kind, index, key, value|
      layout = Project.default_layout
      layout[kind][index][key] = value
      invalid << layout
    end
    layout = Project.default_layout
    layout["tabs"].reverse!
    invalid << layout
    layout = Project.default_layout
    layout["cards"][1] = layout["cards"][0].dup
    invalid << layout
    invalid.each do |value|
      patch layout_studio_project_path(@studio, @project), params: { layout: value }, as: :json
      assert_response :unprocessable_entity
      assert_not @project.reload.context.key?("layout")
      template = Template.capture(@project)
      template.structure["layout"] = value
      assert_not template.valid?
    end
  end

  test "capture create edit and instantiate preserve layout without private project data" do
    @project.update!(context: { "layout" => Project.default_layout, "values" => {} })
    template = Template.capture(@project)
    assert_equal @project.layout, template.structure["layout"]
    assert_not_includes template.structure.to_json, "Private mission"
    assert_not_includes template.structure.to_json, "1234"
    get new_studio_template_path(@studio, project_id: @project.id)
    assert_select "input[name='layout_json']" do |inputs|
      assert_equal @project.layout, JSON.parse(inputs.first["value"])
    end
    post studio_templates_path(@studio), params: { template: { name: "Reusable", category: "Studio", phases_text: "", milestones_text: "", deliverables_text: "" }, layout_json: template.structure["layout"].to_json }
    assert_response :redirect
    saved = Template.where(studio_id: @studio.id).order(:id).last
    patch studio_template_path(@studio, saved), params: { template: { name: "Renamed" } }
    assert_response :redirect
    assert_equal @project.layout, saved.reload.structure["layout"]
    post studio_projects_path(@studio), params: { template_id: saved.id, project: { title: "Fresh" } }
    assert_response :redirect
    fresh = @studio.projects.find_by!(title: "Fresh")
    assert_equal @project.layout, fresh.layout
    assert_nil fresh.mission
    assert_nil fresh.budget_amount
    assert_empty fresh.engagements
    assert_empty fresh.conversations
  end

  test "child summary respects visibility and layout reset preserves child projects" do
    child = @studio.projects.create!(title: "Visible child", parent: @project)
    @studio.projects.create!(title: "Hidden child", parent: @project, visibility: "private")
    layout = @project.layout
    layout["cards"].find { |row| row["key"] == "subprojects" }["visible"] = true
    @project.update!(context: { "layout" => layout })
    get studio_project_path(@studio, @project)
    assert_select ".overview-subprojects", text: /Visible child/
    assert_select ".overview-subprojects", text: /Hidden child/, count: 0
    value = @project.reload.layout
    value["cards"].find { |card| card["key"] == "subprojects" }["visible"] = false
    patch layout_studio_project_path(@studio, @project), params: { layout: value }, as: :json
    assert_response :success
    get studio_project_path(@studio, @project)
    assert_select ".overview-subprojects", count: 0
    assert child.reload.persisted?
    patch layout_studio_project_path(@studio, @project), params: { reset: "true" }, as: :json
    get studio_project_path(@studio, @project)
    assert_select ".overview-subprojects", count: 0
  end

  test "template creation rejects forged and malformed layout JSON" do
    assert_no_difference "Template.count" do
      [ "not JSON", { "tabs" => [], "cards" => [], "private" => "secret" }.to_json ].each do |value|
        post studio_templates_path(@studio), params: { template: { name: "Invalid", category: "Studio", phases_text: "", milestones_text: "", deliverables_text: "" }, layout_json: value }
        assert_response :unprocessable_entity
      end
    end
  end

  test "layout mutations respect studio and private project access" do
    foreign = Studio.create!(name: "Other").projects.create!(title: "Other")
    private_project = @studio.projects.create!(title: "Private", visibility: "private")
    [ foreign, private_project ].each do |project|
      patch layout_studio_project_path(@studio, project), params: { layout: Project.default_layout }, as: :json
      assert_response :not_found
    end
  end
end
