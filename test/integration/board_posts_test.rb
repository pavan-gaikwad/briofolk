require "test_helper"

# @covers PROJECT_WORK.board
class BoardPostsTest < ActionDispatch::IntegrationTest
  setup do
    @author = users(:one)
    @member = users(:two)
    @owner = User.create!(name: "Studio Owner", email_address: "owner@example.test", password: "passwordpassword", password_confirmation: "passwordpassword")
    @studio = Studio.create!(name: "Board studio")
    @studio.memberships.create!(user: @owner, role: "owner")
    [ @author, @member ].each { |user| @studio.memberships.create!(user: user) }
    @project = @studio.projects.create!(title: "Launch")
    @board = studio_project_board_posts_path(@studio, @project)
    sign_in_as @author
  end

  test "publish with mentions and attachments filter preview pin edit and delete" do
    person = @studio.people.find_by!(user: @member)
    body = "@#{person.studio_name}"
    post @board, params: { board_post: { title: "Launch date", body: body, category: "question", mention_references: reference(person) },
      files: [ fixture_file_upload(Rails.root.join("public/icon.png"), "image/png") ], links: "https://example.test/brief" }
    item = @project.board_posts.sole
    path = studio_project_board_post_path(@studio, @project, item)
    assert_redirected_to path
    follow_redirect!
    assert_select "mark.chat-mention", body
    notification = Notification.find_by!(source: item, user: @member)
    assert_equal path, notification.destination
    assert_equal "Launch · Launch date", notification.context_label
    artifact = item.artifacts.detect { |entry| entry.file.attached? }
    assert_select "a[href=?]", artifact_path(artifact, disposition: "inline"), text: "Preview"
    get artifact_path(artifact, disposition: "inline")
    assert_response :success
    assert_equal "image/png", response.media_type
    assert_match(/inline/, response.headers["Content-Disposition"])
    get @board, params: { category: "update" }
    assert_select ".board-row", count: 0
    get @board, params: { category: "question" }
    assert_select ".board-row", text: /2 attachments/
    activity = StudioActivity.for(@studio, visible_to: @member).find { |event| event.title == "Message board: Launch date" }
    assert_equal body, activity.excerpt
    assert_equal @author.name_in(@studio), activity.author

    patch pin_studio_project_board_post_path(@studio, @project, item)
    assert_predicate item.reload, :pinned?
    patch pin_studio_project_board_post_path(@studio, @project, item)
    assert_not_predicate item.reload, :pinned?
    patch path, params: { board_post: { title: "Final date", lock_version: item.lock_version } }
    assert_response :redirect
    patch path, params: { board_post: { title: "Stale", lock_version: item.lock_version } }
    assert_response :conflict
    assert_equal "Final date", item.reload.title

    post attach_studio_project_board_post_path(@studio, @project, item), params: { links: "https://example.test/new" }
    assert_response :redirect
    link = item.artifacts.find_by!(url: "https://example.test/new")
    delete detach_studio_project_board_post_path(@studio, @project, item, link)
    assert_response :redirect
    assert_equal 2, item.artifacts.count
    sign_in_as @owner
    get edit_studio_project_board_post_path(@studio, @project, item)
    assert_response :success
    delete studio_project_board_post_path(@studio, @project, item)
    assert_redirected_to @board
    assert_empty @project.board_posts
    assert_empty Artifact.where(owner: item)
  end

  test "members can discuss and follow mention anchors but cannot manage others posts" do
    item = make_post
    path = studio_project_board_post_path(@studio, @project, item)
    link = item.artifacts.create!(url: "https://example.test/team")
    sign_in_as @member
    person = @studio.people.find_by!(user: @author)
    prior_update = @project.updated_at
    post comment_studio_project_board_post_path(@studio, @project, item),
      params: { comment: { body: "@#{person.studio_name}", mention_references: reference(person) } }
    comment = item.comments.sole
    assert_redirected_to "#{path}#comment-#{comment.id}"
    assert_equal "#{path}#comment-#{comment.id}", Notification.find_by!(source: comment).destination
    assert_operator @project.reload.updated_at, :>, prior_update
    assert_operator item.reload.lock_version, :>, 0
    follow_redirect!
    assert_select "li#comment-#{comment.id} mark"
    assert_select "a", text: "Edit post", count: 0
    post comment_studio_project_board_post_path(@studio, @project, item), params: { comment: { body: "" } }
    assert_response :unprocessable_entity
    get edit_studio_project_board_post_path(@studio, @project, item)
    assert_response :not_found
    get edit_studio_project_board_post_path(@studio, @project, item.id)
    assert_response :not_found
    patch path, params: { board_post: { title: "Overwrite" } }
    assert_response :not_found
    patch pin_studio_project_board_post_path(@studio, @project, item)
    assert_response :not_found
    post attach_studio_project_board_post_path(@studio, @project, item), params: { links: "https://example.test/new" }
    assert_response :not_found
    delete detach_studio_project_board_post_path(@studio, @project, item, link)
    assert_response :not_found
    delete path
    assert_response :not_found
    assert_equal [ link ], item.artifacts.reload.to_a
    assert_equal "Team update", item.reload.title
  end

  test "reject invalid posts attachments and forged client visibility atomically" do
    get new_studio_project_board_post_path(@studio, @project)
    assert_select "input[name='board_post[visible_to_clients]']", count: 0
    assert_no_difference [ "BoardPost.count", "Artifact.count" ] do
      post @board, params: { board_post: { title: "Draft", body: "Text", visible_to_clients: true } }
      assert_response :unprocessable_entity
      assert_select "[role=alert]", text: /disabled in studio settings/
      [ "http://example.test/file", Array.new(11, "https://example.test/file").join("\n") ].each do |links|
        post @board, params: { board_post: { title: "Draft", body: "Text" }, links: links }
        assert_response :unprocessable_entity
      end
    end
    item = make_post
    path = studio_project_board_post_path(@studio, @project, item)
    patch path, params: { board_post: { title: "Forged", visible_to_clients: true } }
    assert_response :unprocessable_entity
    assert_not item.reload.visible_to_clients?
    assert_equal "Team update", item.title
    10.times { item.artifacts.create!(url: "https://example.test/file") }
    post attach_studio_project_board_post_path(@studio, @project, item), params: { links: "https://example.test/extra" }
    assert_response :unprocessable_entity
    assert_equal 10, item.artifacts.count
  end

  test "enabled setting offers creation only visibility and all permanent indicators" do
    @studio.update!(client_item_visibility_enabled: true)
    get new_studio_project_board_post_path(@studio, @project)
    assert_select "input[type=checkbox][name='board_post[visible_to_clients]']"
    post @board, params: { board_post: { title: "Shared", body: "Ready for review", visible_to_clients: true } }
    item = @project.board_posts.sole
    path = studio_project_board_post_path(@studio, @project, item)
    assert_redirected_to path
    assert_predicate item, :visible_to_clients?
    get @board
    assert_select ".board-row .client-visibility-badge", "Visible to client"
    get path
    assert_select "header .client-visibility-badge", "Visible to client"
    assert_select ".client-visibility-badge + form.comment-composer"
    get edit_studio_project_board_post_path(@studio, @project, item)
    assert_select "input[name='board_post[visible_to_clients]']", count: 0
    patch path, params: { board_post: { visible_to_clients: false } }
    assert_response :unprocessable_entity
    assert_predicate item.reload, :visible_to_clients?
  end

  test "foreign and inaccessible private posts stay outside board search and activity" do
    foreign = Studio.create!(name: "Elsewhere").projects.create!(title: "Foreign")
    hidden = @studio.projects.create!(title: "Private", visibility: "private")
    [ foreign, hidden ].each do |project|
      item = project.board_posts.create!(user: @author, title: "Secret board", body: "Secret detail")
      item.artifacts.create!(url: "https://example.test/secret")
      get studio_project_board_posts_path(project.studio, project)
      assert_response :not_found
      get studio_project_board_post_path(@studio, @project, item)
      assert_response :not_found
      post comment_studio_project_board_post_path(project.studio, project, item), params: { comment: { body: "No access" } }
      assert_response :not_found
    end
    get studio_search_path(@studio, q: "secret")
    assert_select ".search-hit", count: 0
    assert_not StudioActivity.for(@studio, visible_to: @author).any? { |event| event.title.include?("Secret board") }
  end

  private
    def make_post
      @project.board_posts.create!(user: @author, title: "Team update", body: "Draft ready")
    end

    def reference(person)
      text = "@#{person.studio_name}"
      [ { field: "body", start: 0, end: text.length, text: text, person_id: person.id } ].to_json
    end
end
