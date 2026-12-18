require "test_helper"

# @covers WORKSPACE_SEARCH.query
class WorkspaceSearchTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @studio = Studio.create!(name: "Small Hours")
    @studio.memberships.create!(user: @user, display_name: "Mira at Small Hours")
    @other = Studio.create!(name: "Elsewhere")
    @other.memberships.create!(user: users(:two))
  end

  test "SEARCH_SUCCESS" do
    sign_in_as @user
    project = @studio.projects.create!(title: "North reel", mission: "A quiet film")
    task = project.tasks.create!(title: "Cut the north reel", description: "Assembly")
    client = @studio.clients.create!(name: "North Client", notes: "Retainer")
    person = @studio.people.create!(name: "North Person", email_address: "north.person@example.test")
    conversation = project.conversations.create!(title: "North conversation")
    conversation.messages.create!(body: "The north note", user: @user)
    comment = project.comments.create!(body: "North comment", user: @user, commentable: task)
    decision = project.decisions.create!(statement: "Keep the north ending", user: @user)
    decision_comment = project.comments.create!(body: "North decision note", user: @user, commentable: decision)
    board = project.board_posts.create!(title: "Board schedule", body: "North timeline", user: @user)
    board.artifacts.create!(url: "https://example.test/north-board")
    board.comments.create!(project: project, user: @user, body: "North board reply")
    file = project.artifacts.new
    file.file.attach(io: StringIO.new("reel"), filename: "north-reel.txt", content_type: "text/plain")
    file.save!
    link = project.artifacts.create!(url: "https://example.test/north-link")
    older = @studio.projects.create!(title: "Older north", updated_at: 2.days.ago)
    newer = @studio.projects.create!(title: "Newer north", updated_at: 1.hour.ago)

    get studio_search_path(@studio, q: "north")
    assert_response :success
    assert_select "h2", "Projects"
    assert_select "h2", "Tasks"
    assert_select "h2", "Clients"
    assert_select "h2", "People"
    assert_select "h2", "Conversations"
    assert_select "h2", "Comments"
    assert_select "h2", "Decisions"
    assert_select "h2", "Message board"
    board_path = studio_project_board_post_path(@studio, project, board)
    [ /Board schedule/, /north-board/, /North board reply/ ].each do |label|
      assert_select "a.search-hit[href=?]", board_path, text: label
    end
    assert_select "h2", "Files"
    assert_select "a.search-hit[href='#{studio_project_path(@studio, project)}']", text: /North reel/
    assert_select "a.search-hit[href='#{studio_project_task_path(@studio, project, task)}']", text: /Cut the north reel/
    assert_select "a.search-hit[href='#{studio_client_path(@studio, client)}']", text: /North Client/
    assert_select "a.search-hit[href='#{studio_person_path(@studio, person)}']", text: /North Person/
    assert_select "a.search-hit[href='#{studio_project_conversation_path(@studio, project, conversation)}']", text: /North conversation/
    assert_select "a.search-hit[href='#{studio_project_comments_path(@studio, project, task_id: task.id)}']", text: /North comment/
    assert_select "a.search-hit[href='#{studio_project_decision_path(@studio, project, decision)}']", text: /North decision note/
    assert_select "a.search-hit[href='#{studio_project_decision_path(@studio, project, decision)}']", text: /Keep the north ending/
    assert_select "a.search-hit[href='#{studio_project_artifacts_path(@studio, project)}']", text: /north-reel.txt/
    assert_select "a.search-hit[href='#{studio_project_artifacts_path(@studio, project)}']", text: /north-link/
    assert_operator response.body.index("Newer north"), :<, response.body.index("Older north")
    assert_equal comment.project, decision_comment.project
    assert_equal newer.studio, older.studio

    21.times { |index| @studio.projects.create!(title: "Batch north #{index}") }
    get studio_search_path(@studio, q: "Batch north")
    assert_select ".search-group[aria-label='Projects'] a.search-hit", count: 20
    assert_select ".search-group[aria-label='Projects'] .search-more", text: "1 more"
  end

  test "SEARCH_BLANK_SUCCESS" do
    @studio.projects.create!(title: "Visible project")
    sign_in_as @user
    get studio_path(@studio)
    assert_select "input[name=q]"
    get studio_search_path(@studio, q: "   ")
    assert_response :success
    assert_select "input[name=q]"
    assert_select "a.search-hit", count: 0
  end

  test "SEARCH_EMPTY_SUCCESS" do
    @studio.projects.create!(title: "Visible project")
    sign_in_as @user
    get studio_search_path(@studio, q: "missing-token")
    assert_response :success
    assert_select "a.search-hit", count: 0
    assert_select ".search-empty", "No matches"
  end

  test "SEARCH_ARCHIVED_SUCCESS" do
    client = @studio.clients.create!(name: "Archived North", archived_at: Time.current)
    sign_in_as @user
    get studio_search_path(@studio, q: "Archived North")
    assert_response :success
    assert_select "a.search-hit[href='#{studio_client_path(@studio, client)}']", text: /Archived North/
    assert_select "a.search-hit small", "Archived"
  end

  test "SEARCH_UNAUTHENTICATED_SCENARIO" do
    get studio_search_path(@studio, q: "north")
    assert_redirected_to new_session_path
  end

  test "SEARCH_GUEST_SCENARIO" do
    project = @studio.projects.create!(title: "Private north")
    person = @studio.people.create!(name: "Guest", email_address: "guest@example.test")
    engagement = project.engagements.create!(person: person, role: "Reviewer", access_until: 1.day.from_now)
    engagement.accept!(engagement.issue!)
    guest_session = engagement.guest_sessions.order(:id).last
    ActionDispatch::TestRequest.create.cookie_jar.tap do |jar|
      jar.signed[:guest_session_id] = guest_session.id
      cookies["guest_session_id"] = jar[:guest_session_id]
    end
    get studio_search_path(@studio, q: "Private")
    assert_response :not_found
    assert_not_includes response.body, "Private north"
  end

  test "SEARCH_ISOLATED_SUCCESS" do
    @other.projects.create!(title: "Foreign north")
    @other.clients.create!(name: "Foreign north", notes: "Secret notes")
    sign_in_as @user
    get studio_search_path(@studio, q: "Foreign north")
    assert_response :success
    assert_select "a.search-hit", count: 0
    assert_not_includes response.body, "Secret notes"
  end

  test "SEARCH_FOREIGN_SCENARIO" do
    secret = @other.clients.create!(name: "Hidden client", notes: "Do not leak")
    sign_in_as @user
    get studio_search_path(@other, q: secret.name)
    assert_response :not_found
    assert_not_includes response.body, "Do not leak"
  end

  test "SEARCH_LOGIN_EMAIL_SCENARIO" do
    member = User.create!(name: "Login Name", email_address: "nia.login@example.test", password: "passwordpassword", password_confirmation: "passwordpassword")
    @studio.memberships.create!(user: member, display_name: "Nia Cole")
    @studio.people.find_by!(user: member).update!(email_address: "nia.studio@example.test")
    sign_in_as @user
    get studio_search_path(@studio, q: "nia.login@example.test")
    assert_response :success
    assert_select "a.search-hit", count: 0
    get studio_search_path(@studio, q: "Nia Cole")
    assert_select "a.search-hit", text: /Nia Cole/
    get studio_search_path(@studio, q: "nia.studio@example.test")
    assert_select "a.search-hit", text: /Nia Cole/
  end

  test "SEARCH_INVALID_SCENARIO" do
    @studio.projects.create!(title: "North reel")
    sign_in_as @user
    get studio_search_path(@studio, q: "n" * 201)
    assert_response :unprocessable_entity
    assert_select "[role=alert]", text: /200 characters or fewer/
    assert_select "a.search-hit", count: 0
    assert_select "main", text: /North reel/, count: 0
  end

  test "SEARCH_UNSCOPED_SUCCESS" do
    get root_path
    assert_select "input[name=q]", count: 0
    get new_session_path
    assert_select "input[name=q]", count: 0
    sign_in_as @user
    get studios_path
    assert_select "input[name=q]", count: 0
    get pricing_path
    assert_select "input[name=q]", count: 0
  end

  test "panel request returns the grouped results without the workspace frame" do
    project = @studio.projects.create!(title: "Panel north")
    sign_in_as @user
    get studio_search_path(@studio, q: "Panel", panel: 1)
    assert_response :success
    assert_select "a.search-hit[href='#{studio_project_path(@studio, project)}']"
    assert_select "header.workspace-toolbar", count: 0
  end
end
