require "test_helper"

class TaskDetailsTest < ActionDispatch::IntegrationTest
  setup do
    @studio = Studio.create!(name: "Task studio")
    @studio.memberships.create!(user: users(:one))
    @project = @studio.projects.create!(title: "Film")
    @task = @project.tasks.create!(title: "First cut")
    sign_in_as users(:one)
  end

  teardown do
    ActiveStorage::Blob.find_each { |blob| blob.delete }
  end

  test "task page links back to the project" do
    get studio_project_task_path(@studio, @project, @task)
    assert_response :success
    assert_select "a.task-back[href=?]", studio_project_path(@studio, @project), text: /Back to Film/
    assert_select "turbo-frame#task_details form#task-details-form"
  end

  test "task panel saves description comments files and links and updates its row" do
    get studio_project_task_path(@studio, @project, @task), headers: { "Turbo-Frame" => "task_details" }
    assert_response :success
    assert_select "turbo-frame#task_details"
    assert_select ".task-back", count: 0
    patch studio_project_task_path(@studio, @project, @task), params: { task: { title: "Final cut", description: "A warm opening.", lock_version: @task.lock_version } }, headers: { "Turbo-Frame" => "task_details" }
    assert_response :success
    assert_equal "A warm opening.", @task.reload.description
    assert_select "turbo-stream[action=replace][target='task-row-#{@task.id}']"
    assert_select "turbo-stream[action=replace][target=tasks]", text: /Final cut/
    assert_select "turbo-stream[action=replace][target=overdue]", text: /No overdue work/
    post comment_studio_project_task_path(@studio, @project, @task), params: { comment: { body: "Keep the opening shot." } }, headers: { "Turbo-Frame" => "task_details" }
    assert_response :success
    assert_equal users(:one), @task.comments.last.user
    assert_select ".comment-body", text: "Keep the opening shot."
    upload = Rack::Test::UploadedFile.new(StringIO.new("First draft"), "text/plain", original_filename: "draft.txt")
    assert_difference "Artifact.count", 2 do
      post attach_studio_project_task_path(@studio, @project, @task), params: { files: [ upload ], links: "https://example.com/reference" }, headers: { "Turbo-Frame" => "task_details" }
      assert_response :success
    end
    file = @task.artifacts.detect { |item| item.file.attached? }
    get artifact_path(file)
    assert_response :success
    assert_equal "First draft", response.body
    get studio_project_path(@studio, @project)
    assert_select ".project-activity", text: /Keep the opening shot/
    assert_difference "Artifact.count", -1 do
      delete detach_studio_project_task_path(@studio, @project, @task, artifact_id: file.id), headers: { "Turbo-Frame" => "task_details" }
      assert_response :success
    end
  end

  test "panel rejects invalid descriptions stale edits empty comments and unsafe uploads" do
    path = studio_project_task_path(@studio, @project, @task)
    patch path, params: { task: { description: "a" * 10001, lock_version: @task.lock_version } }, headers: { "Turbo-Frame" => "task_details" }
    assert_response :unprocessable_entity
    assert_equal "", @task.reload.description
    @task.update!(description: "Newer edit")
    patch path, params: { task: { description: "Stale edit", lock_version: 0 } }, headers: { "Turbo-Frame" => "task_details" }
    assert_response :unprocessable_entity
    assert_equal "Newer edit", @task.reload.description
    assert_no_difference "Comment.count" do
      post comment_studio_project_task_path(@studio, @project, @task), params: { comment: { body: " " } }, headers: { "Turbo-Frame" => "task_details" }
      assert_response :unprocessable_entity
    end
    assert_no_difference [ "Artifact.count", "ActiveStorage::Blob.count" ] do
      post attach_studio_project_task_path(@studio, @project, @task), params: { links: "javascript:alert(1)" }, headers: { "Turbo-Frame" => "task_details" }
      assert_response :unprocessable_entity
      assert_select "turbo-frame#task_details [role=alert]"
    end
  end

  test "task panels and attachments stay scoped to their project and core team" do
    other = @studio.projects.create!(title: "Other")
    foreign = other.tasks.create!(title: "Private task")
    reference = other.artifacts.create!(url: "https://example.com/private")
    get studio_project_task_path(@studio, @project, foreign)
    assert_response :not_found
    post attach_studio_project_task_path(@studio, @project, foreign), params: { links: "https://example.com" }, headers: { "Turbo-Frame" => "task_details" }
    assert_response :not_found
    delete detach_studio_project_task_path(@studio, @project, @task, artifact_id: reference.id), headers: { "Turbo-Frame" => "task_details" }
    assert_response :not_found
    foreign_phase = other.phases.create!(title: "Other phase")
    patch studio_project_task_path(@studio, @project, @task), params: { task: { phase_id: foreign_phase.id } }, headers: { "Turbo-Frame" => "task_details" }
    assert_response :unprocessable_entity
    assert_nil @task.reload.phase_id
    sign_in_as users(:two)
    get studio_project_task_path(@studio, @project, @task)
    assert_response :not_found
    post comment_studio_project_task_path(@studio, @project, @task), params: { comment: { body: "Not allowed" } }, headers: { "Turbo-Frame" => "task_details" }
    assert_response :not_found
    delete session_path
    get studio_project_task_path(@studio, @project, @task)
    assert_response :redirect
  end
  # @covers PROJECT_WORK.structure
  test "checklist writes validate input and return live progress or a page redirect" do
    path = studio_project_task_subtasks_path(@studio, @project, @task)
    headers = { "Turbo-Frame" => "task_details" }
    post path, params: { subtask: { title: "Opening" } }
    assert_redirected_to studio_project_task_path(@studio, @project, @task)
    assert_response :see_other
    item = @task.subtasks.sole
    post path, params: { subtask: { title: " " } }, headers: headers
    assert_response :unprocessable_entity
    assert_equal 1, @task.subtasks.count
    item_path = studio_project_task_subtask_path(@studio, @project, @task, item)
    patch item_path, params: { subtask: { title: "x" * 141 } }, headers: headers
    assert_response :unprocessable_entity
    assert_equal "Opening", item.reload.title
    patch item_path, params: { subtask: { done: true } }, headers: headers
    assert_response :success
    assert_select "turbo-stream[target=?] .task-subtask-badge", "task-row-#{@task.id}", text: "1/1"
    patch move_studio_project_task_subtask_path(@studio, @project, @task, item), params: { direction: "left" }, headers: headers
    assert_response :unprocessable_entity
    assert_equal "todo", @task.reload.status
    delete item_path, headers: headers
    assert_response :success
    assert_select ".task-subtask-badge", count: 0
  end

  test "all checklist changes require access to the parent studio project and task" do
    foreign = Studio.create!(name: "Other studio").projects.create!(title: "Foreign")
    private_project = @studio.projects.create!(title: "Private", visibility: "private")
    [ foreign, private_project ].each do |project|
      task = project.tasks.create!(title: "Secret work")
      item = task.subtasks.create!(title: "Secret item")
      args = [ project.studio, project, task ]
      post studio_project_task_subtasks_path(*args), params: { subtask: { title: "Bad" } }
      assert_response :not_found
      patch studio_project_task_subtask_path(*args, item), params: { subtask: { done: true } }
      assert_response :not_found
      patch move_studio_project_task_subtask_path(*args, item), params: { direction: "up" }
      assert_response :not_found
      delete studio_project_task_subtask_path(*args, item)
      assert_response :not_found
      delete studio_project_task_subtask_path(@studio, @project, @task, item)
      assert_response :not_found
      assert_equal [ item ], task.subtasks.reload
      assert_not item.reload.done?
    end
  end
end
