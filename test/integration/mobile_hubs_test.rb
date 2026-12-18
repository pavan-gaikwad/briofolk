require "test_helper"

# @covers GUEST_COLLABORATION.sharing
# @covers GUEST_COLLABORATION.conversations
# @covers PRIVATE_PROJECTS.access
# @covers STUDIO_FOUNDATION.shell
class MobileHubsTest < ActionDispatch::IntegrationTest
  setup do
    @studio = Studio.create!(name: "QuietDigital")
    @studio.memberships.create!(user: users(:one))
    @studio.memberships.create!(user: users(:two), display_name: "Mira Rao")
    @project = @studio.projects.create!(title: "Autumn Record")
    @other_project = @studio.projects.create!(title: "Tour Visuals")
    @secret_project = @studio.projects.new(title: "Secret Soundtrack", visibility: "private")
    @secret_project.plan_actor = users(:two)
    @secret_project.save!
  end

  test "studio projects directory links directly to project tasks and isolates private projects" do
    sign_in_as users(:one)
    ProjectPreference.create!(user: users(:one), project: @other_project, favorited: true)

    get studio_projects_path(@studio)
    assert_response :success
    assert_select "a.project-directory-link[href=?]", work_studio_project_path(@studio, @project)
    assert_select "a.project-directory-link[href=?]", work_studio_project_path(@studio, @other_project)
    assert_no_match "Secret Soundtrack", response.body
    assert_select ".mobile-tabbar a.mobile-tab", count: 5

    get studio_projects_path(@studio, projects_view: "favorites")
    assert_response :success
    assert_select ".project-directory-list", text: /Tour Visuals/
    assert_select ".project-directory-list a", text: /Autumn Record/, count: 0
  end

  test "studio files hub lists filters uploads downloads and enforces private project boundaries" do
    @project.artifacts.create!(url: "https://example.com/mix-notes")
    secret_link = @secret_project.artifacts.create!(url: "https://example.com/secret-score")

    get studio_files_path(@studio)
    assert_redirected_to new_session_path

    sign_in_as users(:one)
    Tempfile.create([ "session-notes", ".txt" ]) do |temp|
      temp.write("rough mix notes for track 1")
      temp.rewind
      uploaded = Rack::Test::UploadedFile.new(temp.path, "text/plain", original_filename: "session-notes.txt")
      assert_difference -> { @other_project.artifacts.count }, 1 do
        post studio_files_path(@studio), params: { project_id: @other_project.to_param, files: [ uploaded ] }
      end
      assert_redirected_to studio_files_path(@studio)
    end

    file_artifact = @other_project.artifacts.order(:id).last
    get studio_files_path(@studio)
    assert_response :success
    assert_match "session-notes.txt", response.body
    assert_match "https://example.com/mix-notes", response.body
    assert_no_match secret_link.url, response.body
    assert_select "a[href=?]", artifact_path(file_artifact)

    get studio_files_path(@studio, filter: "files")
    assert_match "session-notes.txt", response.body
    assert_no_match "https://example.com/mix-notes", response.body

    get studio_files_path(@studio, filter: "links")
    assert_match "https://example.com/mix-notes", response.body
    assert_no_match "session-notes.txt", response.body

    get studio_files_path(@studio, project_id: @project.to_param)
    assert_match "https://example.com/mix-notes", response.body
    assert_no_match "session-notes.txt", response.body

    get artifact_path(file_artifact)
    assert_response :success
    assert_equal "rough mix notes for track 1", response.body

    post studio_files_path(@studio), params: { project_id: @secret_project.to_param, links: "https://example.com/intrusion" }
    assert_response :not_found
  end

  test "studio messages hub combines chats active comment threads and mentions without leaking private work" do
    chat = Conversation.group_for(@project)
    person_one = @studio.people.find_by!(user: users(:one))
    chat.messages.create!(
      user: users(:two),
      body: "Hey @#{person_one.studio_name} listen to the drum bus",
      mention_ids: [ person_one.id ]
    )
    task = @project.tasks.create!(title: "Master vinyl side A", plan_actor: users(:one))
    Comment.create!(project: @project, commentable: task, user: users(:two), body: "Checked peak headroom at -1 dBTP.")
    deleted_task = @project.tasks.create!(title: "Discarded take", plan_actor: users(:one), deleted_at: Time.current)
    Comment.create!(project: @project, commentable: deleted_task, user: users(:two), body: "Should stay hidden.")

    secret_chat = Conversation.group_for(@secret_project)
    secret_chat.messages.create!(user: users(:two), body: "Confidential cue sheet")

    sign_in_as users(:one)
    get studio_messages_path(@studio)
    assert_response :success
    assert_match "listen to the drum bus", response.body
    assert_match "Master vinyl side A", response.body
    assert_match "Checked peak headroom", response.body
    assert_no_match "Should stay hidden", response.body
    assert_no_match "Confidential cue sheet", response.body

    get studio_messages_path(@studio, filter: "mentions")
    assert_response :success
    assert_match "listen to the drum bus", response.body
    assert_no_match "Checked peak headroom", response.body

    get studio_messages_path(@studio, filter: "chats")
    assert_response :success
    assert_match "Autumn Record", response.body
    assert_match "Tour Visuals", response.body
    assert_no_match "Secret Soundtrack", response.body
  end

  test "messages shows a read task thread as unread after a later comment from another member" do
    sign_in_as users(:one)
    task = @project.tasks.create!(title: "Review master", plan_actor: users(:one))
    freeze_time do
      task.comments.create!(project: @project, user: users(:two), body: "First mix")
      TaskRead.mark_read!(user: users(:one), task: task)
      get studio_messages_path(@studio)
      assert_response :success
      assert_select ".studio-thread-item:not(.is-unread)", text: /First mix/ do
        assert_select ".popover-unread-dot", count: 0
      end

      travel 1.minute
      task.comments.create!(project: @project, user: users(:two), body: "Updated mix")
      get studio_messages_path(@studio)
      assert_response :success
      assert_select ".studio-thread-item.is-unread", text: /Updated mix/ do
        assert_select ".popover-unread-dot", count: 1
      end
    end
  end

  test "notifications inbox supports activity tab with private project isolation" do
    Decision.create!(project: @project, user: users(:two), statement: "Ship 24-bit WAV masters")
    Decision.create!(project: @secret_project, user: users(:two), statement: "Secret licensing terms")

    sign_in_as users(:one)
    get studio_notifications_path(@studio, tab: "activity")
    assert_response :success
    assert_match "Ship 24-bit WAV masters", response.body
    assert_no_match "Secret licensing terms", response.body
  end
end
