require "test_helper"

# @covers PROJECT_WORK.structure
# @covers STUDIO_FOUNDATION.shell
class UxUpgradeTest < ActionDispatch::IntegrationTest
  setup do
    @studio = Studio.create!(name: "Grammar studio")
    @user = users(:one)
    @studio.memberships.create!(user: @user)
    @studio.memberships.create!(user: users(:two))
    @project = @studio.projects.create!(title: "Autumn sessions")
    sign_in_as @user
  end

  test "literal grammar strips tokens while preserving UTF16 mention offsets" do
    person = @studio.people.find_by!(user: users(:two))
    title = "🎵 #Autumn sessions !tomorrow Mix @#{person.studio_name}"
    start = title.split("@").first.encode("UTF-16LE").bytesize / 2
    text = "@#{person.studio_name}"
    refs = [ { field: "title", start: start, end: start + text.length, text: text, person_id: person.id } ]
    post studio_tasks_path(@studio), params: { work_item: { title: title, mention_references: refs.to_json } }
    assert_response :see_other
    task = @project.tasks.last
    assert_equal "🎵   Mix #{text}", task.title
    assert_equal @studio.today + 1, task.target_on
    assert_equal person.id, task.assignee_id
    assert_equal @user.id, task.created_by_id
    assert_equal @user.id, task.assigned_by_id
    assert_equal 9, task.mention_references.first["start"]
    get studio_path(@studio, tasks_view: "assigned")
    assert_select ".studio-task-list", text: /Mix/
  end

  test "missing project and invisible project do not create tasks" do
    assert_no_difference "Task.count" do
      post studio_tasks_path(@studio), params: { work_item: { title: "Choose me" } }
      assert_response :unprocessable_entity
      assert_select "[role=alert]", text: "Choose a project with #project"
      hidden = @studio.projects.create!(title: "Secret", visibility: "private")
      post studio_tasks_path(@studio), params: { project_id: hidden.to_param, work_item: { title: "No access" } }
      assert_response :not_found
    end
  end

  test "recents favorites all tasks inline edit and scoped undo" do
    task = @project.tasks.create!(title: "Open task")
    done = @project.tasks.create!(title: "Finished task", status: "done")
    get studio_project_path(@studio, @project)
    assert_select ".home-task-list a[data-turbo-frame=task_details][href*=\"return_to=home\"]"
    preference = ProjectPreference.find_by!(user: @user, project: @project)
    accessed = preference.last_accessed_at
    get studio_project_path(@studio, @project)
    assert_equal accessed, preference.reload.last_accessed_at
    patch favorite_studio_project_path(@studio, @project)
    follow_redirect!
    assert_select ".toast-region .flash[role=status]", text: /Project favorited/
    assert_select ".project-favorite[aria-pressed=true]"
    patch default_studio_path(@studio), params: { default: "1", return_to: "studio" }
    follow_redirect!
    assert_select ".toast-region .flash[role=status]", text: /Default studio updated/
    get studio_path(@studio, tasks_view: "all")
    assert_select ".studio-task-list li[data-task-id=?]", task.id
    assert_select ".studio-task-list li[data-task-id=?]", done.id
    patch studio_project_work_item_path(@studio, @project, kind: "tasks", id: task.id), params: { return_to: "studio", work_item: { title: "Renamed", lock_version: task.lock_version } }
    assert_equal "Renamed", task.reload.title
    get studio_project_task_path(@studio, @project, task, return_to: "studio")
    assert_select "button[aria-label='Delete Renamed']"
    delete studio_project_work_item_path(@studio, @project, kind: "tasks", id: task.id), params: { return_to: "studio" }
    follow_redirect!
    assert_select ".toast-region .flash[role=status]", text: /Task deleted.*Undo/
    post studio_project_restore_work_item_path(@studio, @project, kind: "tasks", id: task.id), params: { return_to: "studio" }
    assert Task.exists?(task.id)
  end

  test "natural dates resolve relative to studio date" do
    today = Date.new(2026, 11, 13)
    { "today" => today, "tmrw" => today + 1, "mon" => Date.new(2026, 11, 16), "next week" => Date.new(2026, 11, 16), "30 sep" => Date.new(2027, 9, 30), "sep 30" => Date.new(2027, 9, 30), "2026-11-20" => Date.new(2026, 11, 20) }.each do |token, date|
      assert_equal date, TaskQuickAdd.date(token, today: today)
    end
    assert_nil TaskQuickAdd.date("2026-02-31", today: today)
  end
end
