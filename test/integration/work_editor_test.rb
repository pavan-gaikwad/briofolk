require "test_helper"

class WorkEditorTest < ActionDispatch::IntegrationTest
  setup do
    @studio = Studio.create!(name: "Editor studio")
    @studio.memberships.create!(user: users(:one))
    @project = @studio.projects.create!(title: "Film")
    @phase = @project.phases.create!(title: "Production")
    @other_phase = @project.phases.create!(title: "Post", position: 1)
    @foreign = Studio.create!(name: "Private").projects.create!(title: "Secret")
    sign_in_as users(:one)
  end

  test "inline create edit and reorder persist without crossing project boundaries" do
    3.times do |index|
      post studio_project_work_items_path(@studio, @project, kind: "tasks"), params: { work_item: { title: "Task #{index}", phase_id: @phase.id } }, as: :json
      assert_response :success
      assert_includes response.parsed_body.fetch("html"), "Task #{index}"
    end
    a, b, c = @project.tasks.to_a
    assert_equal [ 0, 1, 2 ], [ a, b, c ].map(&:position)
    patch move_path(c), params: { phase_id: @phase.id, before_id: a.id, lock_version: c.lock_version }, as: :json
    assert_response :success
    assert_equal [ c.id, a.id, b.id ], @project.tasks.reload.pluck(:id)
    patch move_path(c), params: { phase_id: @other_phase.id, lock_version: c.lock_version }, as: :json
    assert_response :conflict
    patch move_path(c), params: { phase_id: @other_phase.id, lock_version: c.reload.lock_version }, as: :json
    assert_response :success
    assert_equal @other_phase, c.reload.phase
    patch move_path(c), params: { phase_id: @other_phase.id, before_id: a.id, lock_version: c.lock_version }, as: :json
    assert_response :not_found
    tomorrow = @project.tasks.create!(title: "Tomorrow", target_on: Date.tomorrow, phase: @other_phase, plan_actor: users(:one))
    patch move_path(c), params: { phase_id: @other_phase.id, before_id: tomorrow.id, lock_version: c.lock_version }, as: :json
    assert_response :not_found
    assert_nil c.reload.target_on
    foreign_phase = @foreign.phases.create!(title: "Secret phase")
    foreign_task = @foreign.tasks.create!(title: "Secret task")
    [ { phase_id: foreign_phase.id }, { phase_id: @phase.id, before_id: foreign_task.id } ].each do |params|
      patch move_path(c), params: params.merge(lock_version: c.lock_version), as: :json
      assert_response :not_found
      assert_equal @other_phase, c.reload.phase
    end
    patch studio_project_work_item_path(@studio, @project, kind: "tasks", id: a.id), params: { work_item: { title: "Edited", status: "in_progress", target_on: @studio.today - 1, lock_version: a.reload.lock_version } }, as: :json
    assert_response :success
    assert_equal "in_progress", a.reload.status
    assert_equal users(:one), a.date_changes.last.user
    get studio_project_path(@studio, @project)
    assert_select "#tasks", text: /Edited/
    assert_select "#overdue", text: /Edited/
    patch studio_project_work_item_path(@studio, @project, kind: "tasks", id: a.id), params: { work_item: { title: "", lock_version: a.lock_version } }, as: :json
    assert_response :unprocessable_entity
    assert_equal "Edited", a.reload.title
    patch studio_project_work_item_path(@studio, @project, kind: "tasks", id: a.id), params: { work_item: { status: "done", lock_version: a.lock_version } }, as: :json
    assert_response :success
    get studio_project_path(@studio, @project)
    assert_select "#overdue", text: /Edited/, count: 0
    get studio_project_edit_work_item_path(@studio, @project, kind: "tasks", id: foreign_task.id)
    assert_response :not_found
    delete session_path
    patch move_path(c), params: { phase_id: @phase.id, lock_version: c.lock_version }, as: :json
    assert_response :redirect
  end

  test "lists scope quick add and order tasks and milestones by date within each phase" do
    early = @project.tasks.create!(title: "Prepare", target_on: Date.current + 1, plan_actor: users(:one), position: 9)
    same = @project.tasks.create!(title: "Review", target_on: Date.current + 2, plan_actor: users(:one))
    later = @project.tasks.create!(title: "Deliver", target_on: Date.current + 3, plan_actor: users(:one))
    undated = @project.tasks.create!(title: "Someday")
    milestone = @project.milestones.create!(title: "Approval", target_on: Date.current + 2, phase: @phase, plan_actor: users(:one))
    no_date = @project.milestones.create!(title: "Future milestone", actual_on: Date.current)
    get work_studio_project_path(@studio, @project)
    assert_response :success
    assert_select ".task-list-group[open]" do |groups|
      assert_equal [ @phase.id.to_s, @other_phase.id.to_s, "" ], groups.map { |group| group["data-phase-id"] }
    end
    assert_select ".task-list-group[data-phase-id=?]", @phase.id do
      assert_select "input[name='work_item[phase_id]'][value=?]", @phase.id
      assert_select "input[aria-label=?]", "Add task to Production"
      assert_select "#milestone-row-#{milestone.id}"
      assert_select ".list-count", text: "0 tasks"
    end
    ids = css_select(".task-list-group[data-phase-id=''] .editor-task-list > [id]").map { |node| node["id"] }
    assert_equal [ "task-row-#{early.id}", "task-row-#{same.id}", "task-row-#{later.id}", "task-row-#{undated.id}", "milestone-row-#{no_date.id}" ], ids
    post studio_project_work_items_path(@studio, @project, kind: "tasks"), params: { work_item: { title: "Mix", phase_id: @phase.id, target_on: milestone.target_on } }, as: :json
    assert_response :success
    mix = @phase.project.tasks.find_by!(title: "Mix")
    assert_equal @phase, mix.phase
    html = Nokogiri::HTML.fragment(response.parsed_body.fetch("html"))
    assert_equal [ "task-row-#{mix.id}", "milestone-row-#{milestone.id}" ], html.css(".task-list-group[data-phase-id='#{@phase.id}'] .editor-task-list > [id]").map { |node| node["id"] }
    get work_studio_project_path(@studio, @project)
    assert_select ".editor-milestone", count: 2
    assert_select "#milestone-row-#{milestone.id}", text: /Milestone.*Approval.*Production.*Upcoming/
    assert_select "#milestone-row-#{no_date.id}", text: /Reached.*No date/
    assert_select ".editor-reference", text: /Approval/, count: 0
    patch studio_project_work_item_path(@studio, @project, kind: "tasks", id: later.id),
      params: { work_item: { target_on: Date.current, lock_version: later.lock_version } }, as: :json
    assert_response :success
    html = Nokogiri::HTML.fragment(response.parsed_body.fetch("html"))
    assert_equal "task-row-#{later.id}", html.at_css(".task-list-group[data-phase-id=''] .editor-task-list > [id]")["id"]
  end

  test "not doing closes tasks and can be reopened" do
    task = @project.tasks.create!(title: "Dropped idea", target_on: @studio.today - 1, plan_actor: users(:one))
    path = studio_project_work_item_path(@studio, @project, kind: "tasks", id: task.id)
    patch path, params: { work_item: { status: "not_doing", lock_version: task.lock_version } }, as: :json
    assert_response :success
    assert WorkDependency.complete?(task.reload)
    assert_not @project.tasks.unfinished.exists?(task.id)
    assert_empty StudioNow.new(@studio).groups.values.flatten.select { |row| row[:item] == task }
    get studio_project_path(@studio, @project)
    assert_select "#tasks, #overdue", text: /Dropped idea/, count: 0
    patch path, params: { work_item: { status: "todo", lock_version: task.lock_version } }, as: :json
    assert_response :success
    assert @project.tasks.unfinished.exists?(task.id)
    assert_not WorkDependency.complete?(task.reload)
    patch path, params: { work_item: { status: "unknown", lock_version: task.lock_version } }, as: :json
    assert_response :unprocessable_entity
  end

  test "assign tasks to project people and core members, reassign and clear" do
    core = @studio.people.find_by!(user: users(:one))
    guest = @studio.people.create!(name: "Guest", email_address: "guest@example.com")
    other = @studio.projects.create!(title: "Other project")
    engagement = other.engagements.new(studio: @studio, person: guest, role: "Editor", kind: "collaborator", currency: @studio.currency, access_until: 1.month.from_now)
    engagement.configure_projects(ids: [ other.id, @project.id ], mode: "equal")
    engagement.save!
    outsider = @studio.people.create!(name: "Unrelated", email_address: "unrelated@example.com")
    foreign_person = @foreign.studio.people.create!(name: "Private person", email_address: "private@example.com")

    post studio_project_work_items_path(@studio, @project, kind: "tasks"), params: { work_item: { title: "Assigned task", assignee_id: core.id } }, as: :json
    assert_response :success
    task = @project.tasks.last
    assert_equal core, task.assignee
    assert_includes response.parsed_body.fetch("html"), "Assigned to"
    [ guest.id, "", core.id ].each do |id|
      patch studio_project_work_item_path(@studio, @project, kind: "tasks", id: task.id), params: { work_item: { assignee_id: id, lock_version: task.reload.lock_version } }, as: :json
      assert_response :success
      id.present? ? assert_equal(id, task.reload.assignee_id) : assert_nil(task.reload.assignee_id)
    end
    [ outsider.id, foreign_person.id, 0 ].each do |id|
      patch studio_project_work_item_path(@studio, @project, kind: "tasks", id: task.id), params: { work_item: { assignee_id: id, lock_version: task.reload.lock_version } }, as: :json
      assert_response :unprocessable_entity
      assert_equal core, task.reload.assignee
    end
    get studio_project_edit_work_item_path(@studio, @project, kind: "tasks", id: task.id)
    follow_redirect!
    assert_select "select[name='work_item[assignee_id]'] option", text: guest.name
    assert_select "select[name='work_item[assignee_id]'] option", text: outsider.name, count: 0
  end

  test "projects start active and creation ignores supplied status" do
    assert_equal "active", @project.status
    template = Template.create!(name: "Blank", key: "active-test", category: "Studio", structure: { "phases" => [], "milestones" => [], "deliverables" => [] })
    post studio_projects_path(@studio), params: { template_id: template.id, project: { title: "Ready to work", status: "on_hold" } }
    assert_response :redirect
    assert_equal "active", @studio.projects.find_by!(title: "Ready to work").status
  end

  private
    def move_path(task)
      studio_project_move_work_item_path(@studio, @project, kind: "tasks", id: task.id)
    end
end
