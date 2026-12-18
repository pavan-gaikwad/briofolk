require "test_helper"

# @covers STUDIO_FOUNDATION.isolation
# @covers PROJECT_WORK.structure
# @covers GUEST_COLLABORATION.sharing
# @covers GUEST_COLLABORATION.room
class ClientVisibilityIntegrationTest < ActionDispatch::IntegrationTest
  setup do
    @studio = Studio.create!(name: "Client studio")
    @owner = users(:one)
    @studio.memberships.create!(user: @owner)
    @project = @studio.projects.create!(title: "Cover")
    sign_in_as @owner
  end

  test "owner setting gates all creation paths and failed uploads leave no blobs" do
    @studio.memberships.create!(user: users(:two))
    sign_in_as users(:two)
    patch studio_path(@studio), params: { studio: { client_item_visibility_enabled: "1" } }
    assert_response :forbidden
    assert_not_predicate @studio.reload, :client_item_visibility_enabled?
    task_paths = [ studio_tasks_path(@studio), studio_project_work_items_path(@studio, @project, kind: "tasks") ]
    upload_paths = [ studio_files_path(@studio), studio_project_artifacts_path(@studio, @project) ]
    task_paths.each do |path|
      post path, params: { project_id: @project.to_param, work_item: { title: "Draft", visible_to_clients: "1" } }
      assert_response :unprocessable_entity
    end
    upload_paths.each do |path|
      assert_no_difference [ "Artifact.count", "ActiveStorage::Blob.count" ] do
        post path, params: { project_id: @project.to_param, visible_to_clients: "1", files: [ fixture_file_upload(Rails.root.join("public/icon.png"), "image/png") ] }
        assert_response :unprocessable_entity
      end
    end
    sign_in_as @owner
    patch studio_path(@studio), params: { studio: { client_item_visibility_enabled: "1" } }
    assert_response :redirect
    task_paths.each do |path|
      post path, params: { project_id: @project.to_param, work_item: { title: "Proof", visible_to_clients: "1" } }
      assert_response :redirect
      task = @project.tasks.last
      assert_predicate task, :visible_to_clients?
      patch studio_project_work_item_path(@studio, @project, kind: "tasks", id: task.to_param), params: { work_item: { title: "Edited", visible_to_clients: "0" } }
      assert_predicate task.reload, :visible_to_clients?
      patch studio_project_task_path(@studio, @project, task), params: { task: { title: "Revised", visible_to_clients: "0" } }
      assert_predicate task.reload, :visible_to_clients?
    end
    upload_paths.each do |path|
      post path, params: { project_id: @project.to_param, visible_to_clients: "1", links: "https://example.test/cover" }
      assert_response :redirect
      assert_predicate @project.artifacts.last, :visible_to_clients?
    end
  end

  test "client access rechecks project role and setting for room direct routes downloads and replies" do
    @studio.update!(client_item_visibility_enabled: true)
    client = room(@project, "Reviewer", "client")
    collaborator = room(@project, "Contributor", "collaborator")
    other = room(@studio.projects.create!(title: "Other"), "Neighbor", "client")
    foreign = room(Studio.create!(name: "Foreign", client_item_visibility_enabled: true).projects.create!(title: "Foreign project"), "Stranger", "client")
    post_item = @project.board_posts.create!(title: "Artwork", body: "Shared artwork", user: @owner, visible_to_clients: true)
    attachment = post_item.artifacts.build
    attachment.file.attach(io: File.open(Rails.root.join("public/icon.png")), filename: "art.png", content_type: "image/png")
    attachment.save!
    file = @project.artifacts.build(visible_to_clients: true)
    file.file.attach(attachment.file.blob)
    file.save!
    task = @project.tasks.create!(title: "Check proof", visible_to_clients: true, assignee: @studio.people.find_by!(user: @owner))
    task.subtasks.create!(title: "Check", done: true)
    internal = @project.tasks.create!(title: "Internal task")
    private_post = @project.board_posts.create!(title: "Internal post", body: "Private", user: @owner)
    @project.artifacts.create!(url: "https://example.test/internal")
    client.get guest_room_path
    assert_equal 200, client.response.status
    shared = client.response.parsed_body
    assert_includes shared.at_css("#guest-shared-tasks").text, "Checklist 1/1"
    assert_not_includes shared.at_css("#guest-shared-tasks").text, internal.title
    assert_not_includes shared.at_css("#guest-board").text, private_post.title
    assert_not_includes shared.at_css("#guest-shared-files").text, "example.test/internal"
    assert_nil shared.at_css("#guest-shared-tasks [name*=assignee]")
    client.get board_post_guest_room_path(post_id: private_post.to_param)
    assert_equal 404, client.response.status
    client.post task_comments_guest_room_path(task_id: internal.to_param), params: { comment: { body: "Private" } }
    assert_equal 404, client.response.status
    board = board_post_guest_room_path(post_id: post_item.to_param)
    client.get board_post_guest_room_path(post_id: post_item.id)
    assert_equal 302, client.response.status
    client.get board
    assert_equal 200, client.response.status
    [ attachment, file ].each do |artifact|
      [ "inline", "attachment" ].each do |mode|
        client.get artifact_path(artifact, disposition: mode)
        assert_equal 200, client.response.status
        assert_match mode, client.response.headers["Content-Disposition"]
      end
    end
    replies = [ board_post_comments_guest_room_path(post_id: post_item.to_param), task_comments_guest_room_path(task_id: task.to_param) ]
    replies.each do |url|
      client.post url, params: { comment: { body: " " } }
      assert_equal 422, client.response.status
      assert_match(/blank/, client.response.body)
      client.post url, params: { comment: { body: "Looks good" } }
      assert_equal 303, client.response.status
    end
    assert_no_difference "BoardPost.count" do
      client.post studio_project_board_posts_path(@studio, @project), params: { board_post: { title: "Forbidden", body: "Test" } }
    end
    collaborator.get guest_room_path
    assert_nil collaborator.response.parsed_body.at_css("#guest-board, #guest-shared-tasks, #guest-shared-files")
    [ collaborator, other, foreign ].each do |guest|
      guest.get guest_room_path
      assert_not_includes guest.response.body, post_item.title
      guest.get board
      assert_equal 404, guest.response.status
      replies.each do |url|
        guest.post url, params: { comment: { body: "Forbidden" } }
        assert_equal 404, guest.response.status
      end
      guest.get artifact_path(file)
      assert_equal 404, guest.response.status
    end
    @studio.update!(client_item_visibility_enabled: false)
    client.get guest_room_path
    assert_nil client.response.parsed_body.at_css("#guest-board, #guest-shared-tasks, #guest-shared-files, a[href='#guest-board']")
    client.get board
    assert_equal 404, client.response.status
    replies.each do |url|
      client.post url, params: { comment: { body: "Forbidden" } }
      assert_equal 404, client.response.status
    end
    [ file, attachment ].each do |artifact|
      client.get artifact_path(artifact)
      assert_equal 404, client.response.status
    end
    get studio_project_board_post_path(@studio, @project, post_item)
    assert_select ".client-author-badge", "Client"
    assert_select ".client-visibility-badge"
    assert_select ".comment-list", text: /Looks good/
    assert_equal "Client commented", Notification.for_member(@studio, @owner).find_by!(source: task.comments.sole).label
  end

  private
    def room(project, name, kind)
      person = project.studio.people.create!(name: name, email_address: "#{name.downcase}@example.test")
      guest = project.engagements.create!(person: person, role: name, kind: kind, access_until: 1.day.from_now)
      open_session.tap { |session| session.post guest_invitation_path, params: { token: guest.issue! } }
    end
end
