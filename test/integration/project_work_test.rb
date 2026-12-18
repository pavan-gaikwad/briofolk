require "test_helper"

class ProjectWorkRequestsTest < ActionDispatch::IntegrationTest
  setup do
    @studio = Studio.create!(name: "My studio")
    @studio.memberships.create!(user: users(:one))
    @foreign_studio = Studio.create!(name: "Private studio")
    @foreign = @foreign_studio.projects.create!(title: "Secret project")
    @project = @studio.projects.create!(title: "River")
    Template.install_starters!
    @song = Template.find_by!(key: "song", studio_id: nil)
    sign_in_as users(:one)
  end

  # @covers PROJECT_WORK.templates
  # @covers PROJECT_WORK.home
  test "home contains compact cards with expanded destinations" do
    @project.update!(budget_amount: 1000, mission: "Finish the film", done_when_text: "Client approves the final cut")
    today = @studio.today
    @project.phases.create!(title: "Editing", status: "active")
    @project.phases.create!(title: "Late phase", target_on: today - 2, plan_actor: users(:one))
    @project.milestones.create!(title: "Late milestone", target_on: today - 1, plan_actor: users(:one))
    late = @project.deliverables.create!(title: "Late cut", target_on: today - 1, plan_actor: users(:one))
    @project.deliverables.create!(title: "Already approved", status: "approved", target_on: today - 1, plan_actor: users(:one))
    @project.deliverables.create!(title: "Due today", target_on: today, plan_actor: users(:one))
    @project.deliverables.create!(title: "Review later", status: "submitted", target_on: today + 1, plan_actor: users(:one))
    get studio_project_path(@studio, @project)
    assert_response :success
    assert_select ".project-overview > [data-layout-card]", count: 5
    assert_select "#mission-details", text: /Finish the film.*Done when.*Client approves.*Last updated/m
    assert_select "button[popovertarget='mission-details']", text: /Finish the film/m
    assert_select ".overview-people", count: 0
    assert_select ".overview-conversations a[href=?]", studio_project_conversations_path(@studio, @project)
    assert_select ".overview-updated time[datetime=?]", @project.updated_at.iso8601
    assert_select "#tasks", text: /All tasks are done/
    assert_select "#overdue .work-list li", count: 3
    assert_select "#overdue a[href=?]", studio_project_edit_work_item_path(@studio, @project, kind: "deliverables", id: late.to_param)
    assert_select ".overview-money", count: 0
    assert_select ".project-tabs a[href=?]", studio_project_money_entries_path(@studio, @project), text: "Money"
    assert_select "#tasks, #overdue", text: /Already approved|Due today|Review later|Ready for review|Starting context|Contained projects|Planned work/, count: 0
    @project.update!(budget_amount: nil)
    get studio_project_path(@studio, @project)
    assert_select ".overview-money", count: 0
  end

  test "home lists every unfinished task by due date then state with undated tasks last" do
    today = @studio.today
    expected = [
      [ "Overdue", "todo", today - 1 ],
      [ "Working today", "in_progress", today ],
      [ "Start today", "todo", today ],
      [ "Next week", "todo", today + 7 ],
      [ "Undated active", "in_progress", nil ],
      [ "Undated todo", "todo", nil ]
    ]
    expected.reverse_each do |title, status, date|
      @project.tasks.create!(title: title, status: status, target_on: date, plan_actor: users(:one))
    end
    @project.tasks.create!(title: "Finished", status: "done", target_on: today - 2, plan_actor: users(:one))
    @foreign.tasks.create!(title: "Private task")
    get studio_project_path(@studio, @project)
    assert_response :success
    assert_select "#tasks .work-list li a" do |links|
      assert_equal expected.map(&:first), links.map(&:text)
    end
    overdue = @project.tasks.find_by!(title: "Overdue")
    [ "#tasks a#tasks-task-#{overdue.id}", "#overdue a#overdue-task-#{overdue.id}" ].each do |selector|
      link = css_select(selector).sole
      assert_equal studio_project_task_path(@studio, @project, overdue, return_to: "home"), link["href"]
      assert_equal "task_details", link["data-turbo-frame"]
      assert_equal "click->task-panel#open", link["data-action"]
    end
    assert_select "#tasks a[href*='/work/tasks/']", count: 0
    assert_select "dialog.task-panel turbo-frame#task_details"
    assert_select "#tasks .overdue", count: 1
    assert_select "#tasks", text: /Finished|Private task/, count: 0
    assert_select "#tasks .home-task-date", count: 4
    assert_select "#tasks", text: /No due date/m, count: 0
    assert_select "#in-progress", count: 0
    task = @project.tasks.find_by!(title: "Working today")
    assert_select "#tasks input[type=checkbox]", count: 6
    patch studio_project_work_item_path(@studio, @project, kind: "tasks", id: task.id), params: { return_to: "home", work_item: { status: "done", lock_version: task.lock_version } }
    assert_redirected_to studio_project_path(@studio, @project)
    assert_equal "done", task.reload.status
    follow_redirect!
    assert_select "#tasks .work-list li", count: 5
    assert_select "#tasks a", text: "Working today", count: 0
  end

  # @covers PROJECT_WORK.home
  test "create from preview and render home and work" do
    get new_studio_project_path(@studio)
    assert_response :success
    assert_select "a", text: "Use Song"
    get new_studio_project_path(@studio, template_id: @song.id)
    assert_response :success
    assert_select "textarea", text: /Recording/
    post studio_projects_path(@studio), params: { template_id: @song.id, phase_names: "Sketch\nRecord", project: { title: "Window", mission: "Make a warm record", target_on: "2026-09-12" } }
    assert_response :redirect
    follow_redirect!
    assert_select "h1", "Window"
    project = @studio.projects.find_by!(title: "Window")
    assert_equal %w[Sketch Record], project.phases.pluck(:title)
    assert_equal users(:one), project.plan_changes.last.user
    get work_studio_project_path(@studio, project)
    assert_response :success
    assert_select "a[href=?]", new_studio_template_path(@studio, project_id: project.id), text: "Save as template"
    assert_select ".history-list", text: /Mira/
    assert_no_difference "Project.count" do
      post studio_projects_path(@studio), params: { template_id: @song.id, phase_names: "Record", project: { title: "" } }
      assert_response :unprocessable_entity
      assert_select "textarea#phase_names", "Record"
      assert_select ".creation-option[open]", count: 3
    end
    @song.update_column(:structure, {})
    assert_no_difference "Project.count" do
      post studio_projects_path(@studio), params: { template_id: @song.id, phase_names: "Record", project: { title: "Invalid recipe" } }
      assert_response :unprocessable_entity
    end
  end

  # @covers PROJECT_WORK.home
  # @covers PROJECT_WORK.hierarchy
  # @covers PROJECT_WORK.structure
  # @covers PROJECT_WORK.templates
  test "every nested resource is scoped to the current studio and project" do
    [ studio_project_path(@studio, @foreign), work_studio_project_path(@studio, @foreign), edit_studio_project_path(@foreign_studio, @foreign) ].each do |path|
      get path
      assert_response :not_found
      assert_not_includes response.body, "Secret project"
    end
    patch studio_project_path(@studio, @foreign), params: { project: { title: "Stolen" } }
    assert_response :not_found
    patch studio_project_path(@studio, @project), params: { project: { parent_id: @foreign.id } }
    assert_response :not_found
    private_template = @foreign_studio.templates.create!(key: "secret", name: "Secret", category: "Private", structure: @song.structure)
    get new_studio_project_path(@studio, template_id: private_template.id)
    assert_response :not_found
    post studio_projects_path(@studio), params: { template_id: private_template.id, project: { title: "Copy" } }
    assert_response :not_found
    foreign_phase = @foreign.phases.create!(title: "Secret phase")
    get studio_project_edit_work_item_path(@studio, @project, kind: "phases", id: foreign_phase.id)
    assert_response :not_found
    post studio_project_work_items_path(@studio, @project, kind: "milestones"), params: { work_item: { title: "Wrong", phase_id: foreign_phase.id } }
    assert_response :not_found
    get studio_project_new_work_item_path(@studio, @project, kind: "users")
    assert_response :not_found
  end

  # @covers PROJECT_WORK.mission
  # @covers PROJECT_WORK.history
  # @covers PROJECT_WORK.structure
  test "criteria work date history and stale edits" do
    patch studio_project_path(@studio, @project), params: { project: { done_when_text: "Master approved\nArtwork delivered", lock_version: @project.lock_version } }
    assert_response :redirect
    assert_no_difference "PlanChange.count" do
      patch studio_project_path(@studio, @project), params: { project: { target_on: "2026-09-15", lock_version: @project.lock_version } }
      assert_response :unprocessable_entity
      assert_includes response.body, "Reload the page"
    end
    criterion = @project.reload.done_when.first
    patch criterion_studio_project_path(@studio, @project), params: { criterion_id: criterion["id"], done: "1" }
    assert_response :redirect
    assert @project.reload.done_when.first["done"]
    patch criterion_studio_project_path(@studio, @project), params: { criterion_id: "missing", done: "1" }
    assert_response :not_found
    post studio_project_work_items_path(@studio, @project, kind: "milestones"), params: { work_item: { title: "Master ready", target_on: "2026-09-10" } }
    assert_response :redirect
    item = @project.milestones.last
    patch studio_project_work_item_path(@studio, @project, kind: "milestones", id: item.id), params: { work_item: { target_on: "2026-09-12", lock_version: item.lock_version } }
    assert_response :redirect
    assert_no_difference "PlanChange.count" do
      patch studio_project_work_item_path(@studio, @project, kind: "milestones", id: item.id), params: { work_item: { target_on: "2026-09-13", lock_version: item.lock_version } }
      assert_response :unprocessable_entity
      assert_includes response.body, "Reload the page"
    end
    assert_equal Date.new(2026, 9, 12), item.reload.target_on
    patch studio_project_work_item_path(@studio, @project, kind: "milestones", id: item.id), params: { work_item: { target_on: "not a date", lock_version: item.lock_version } }
    assert_response :unprocessable_entity
    get studio_project_path(@studio, @project)
    assert_select ".work-list", text: /Master ready/
    item.update!(actual_on: "2026-09-14")
    get studio_project_path(@studio, @project)
    assert_select ".work-list", text: /Master ready/, count: 0
  end
end
