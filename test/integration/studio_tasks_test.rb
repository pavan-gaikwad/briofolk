require "test_helper"

# @covers PROJECT_WORK.structure
# @covers STUDIO_FOUNDATION.sessions
class StudioTasksTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @studio = Studio.create!(name: "Daily studio")
    @studio.memberships.create!(user: @user)
    @project = @studio.projects.create!(title: "Album")
    @child = @studio.projects.create!(title: "Mix", parent: @project)
    @person = @studio.people.find_by!(user: @user)
    @task = @child.tasks.create!(title: "Mix vocals", assignee: @person, target_on: @studio.today - 1, plan_actor: @user)
    sign_in_as @user
  end

  test "home defaults to assigned nested tasks and counts contained work on root cards" do
    get studio_path(@studio)
    assert_response :success
    assert_select ".task-filters [aria-current=page]", text: "Assigned to me (1)"
    assert_select ".studio-task-list [data-task-id=?]", @task.id
    assert_select ".project-card", text: /1 task for you/
    assert_select ".task-title-text", text: "Mix vocals"
    assert_select ".task-assignee-pill.is-assigned[aria-label=?]", "Assignee: #{@person.studio_name}" do
      assert_select ".task-assignee-name", text: @person.studio_name.split.first
    end
    assert_select ".studio-task-list a[data-turbo-frame=task_details]", text: "Mix vocals"
    assert_operator response.body.index("Tasks across projects"), :<, response.body.index('id="projects-title"')
  end

  test "empty assignment defaults to open and explicit mine stays empty" do
    @task.update!(assignee: nil)
    get studio_path(@studio)
    assert_select ".task-filters [aria-current=page]", text: "All open (1)"
    assert_includes response.body, "No tasks assigned to you right now"
    get studio_path(@studio, tasks_view: "mine")
    assert_select ".task-filters [aria-current=page]", text: "Assigned to me (0)"
    assert_select ".studio-task-list li", count: 0
  end

  test "workspace filters completed and project scope and excludes private projects" do
    hidden = @studio.projects.create!(title: "Hidden", visibility: "private")
    hidden.tasks.create!(title: "Secret")
    @task.update!(status: "done")
    get studio_tasks_path(@studio, tasks_view: "completed", project_filter: @child.to_param)
    assert_response :success
    assert_select ".studio-task-list li", count: 1
    assert_select ".studio-task-list", text: /Mix vocals/
    assert_not_includes response.body, "Secret"
    get studio_tasks_path(@studio, tasks_view: "open")
    assert_select ".studio-task-list li", count: 0
  end

  test "inline creation completion deletion and undo retain task history" do
    post studio_tasks_path(@studio), params: { project_id: @child.to_param, work_item: { title: "New mix" } }
    assert_redirected_to studio_tasks_path(@studio)
    created = @child.tasks.find_by!(title: "New mix")
    patch studio_project_work_item_path(@studio, @child, kind: "tasks", id: created.id),
      params: { return_to: "studio", work_item: { status: "done", lock_version: created.lock_version } }
    assert_redirected_to studio_path(@studio)
    assert_equal "done", created.reload.status
    artifact = @task.artifacts.create!(file: fixture_file_upload("guest-note.txt", "text/plain"))
    comment = @task.comments.create!(project: @child, user: @user, body: "Keep this discussion")
    dependency = WorkDependency.create!(studio: @studio, prerequisite: @task, dependent: created, user: @user)
    history = @task.date_changes.count
    delete studio_project_work_item_path(@studio, @child, kind: "tasks", id: @task.id), params: { return_to: "tasks" }
    assert_redirected_to studio_tasks_path(@studio)
    assert_not Task.exists?(@task.id)
    get artifact_path(artifact)
    assert_response :not_found
    assert_not WorkDependency.active.exists?(dependency.id)
    get studio_path(@studio)
    assert_response :success
    get work_studio_project_path(@studio, @child)
    assert_response :success
    assert_includes response.body, "Mix vocals"
    get studio_project_task_path(@studio, @child, @task)
    assert_response :not_found
    post studio_project_restore_work_item_path(@studio, @child, kind: "tasks", id: @task.id), params: { return_to: "tasks" }
    assert_redirected_to studio_tasks_path(@studio)
    assert_equal history, @task.reload.date_changes.count
    assert_equal comment, @task.comments.first
    get artifact_path(artifact)
    assert_response :success
    assert WorkDependency.active.exists?(dependency.id)
    assert Task.exists?(@task.id)
  end

  test "review filters use visible submitted prerequisites and finished roots remain discoverable" do
    deliverable = @project.deliverables.create!(title: "Rough cut", status: "submitted")
    WorkDependency.create!(studio: @studio, prerequisite: deliverable, dependent: @task, user: @user)
    finished = @studio.projects.create!(title: "Released", status: "complete")
    get studio_path(@studio, tasks_view: "reviews")
    assert_select ".task-filters [aria-current=page]", text: "Waiting on review (1)"
    assert_select ".studio-task-list [data-task-id=?]", @task.id
    assert_select "details.finished-projects strong", text: finished.title
    @project.update!(status: "complete")
    get studio_path(@studio)
    assert_select "details.finished-projects", count: 0
    assert_select ".project-card strong", text: finished.title
  end

  test "delete and restore cannot cross projects" do
    delete studio_project_work_item_path(@studio, @project, kind: "tasks", id: @task.id)
    assert_response :not_found
    post studio_project_restore_work_item_path(@studio, @project, kind: "tasks", id: @task.id)
    assert_response :not_found
    assert Task.exists?(@task.id)
  end

  test "sign in uses explicit default rather than last visited studio and rejects stale membership" do
    other = Studio.create!(name: "Other studio")
    membership = other.memberships.create!(user: @user)
    membership.set_default!(true)
    get studio_path(@studio)
    delete session_path
    post session_path, params: { email_address: @user.email_address, password: "password" }
    assert_redirected_to studio_url(other)
    delete session_path
    membership.destroy!
    post session_path, params: { email_address: @user.email_address, password: "password" }
    assert_redirected_to studio_url(@studio)
  end
end
