require "test_helper"

class CommentsTest < ActionDispatch::IntegrationTest
  setup do
    @studio = Studio.create!(name: "Comments studio")
    @studio.memberships.create!(user: users(:one))
    @project = @studio.projects.create!(title: "Film")
    @task = @project.tasks.create!(title: "First cut")
    @link = @project.artifacts.create!(url: "https://example.com/reference")
    sign_in_as users(:one)
  end

  test "task file and link comments appear in project and studio activity with source links" do
    file = @project.artifacts.new
    file.file.attach(io: StringIO.new("Draft"), filename: "draft.txt", content_type: "text/plain")
    file.save!
    [ { task_id: @task.id }, { artifact_id: @link.id }, { artifact_id: file.id } ].each_with_index do |subject, index|
      assert_difference "Comment.count", 1 do
        post studio_project_comments_path(@studio, @project, **subject), params: { comment: { body: "Review note #{index}", user_id: users(:two).id, project_id: 0 } }
        assert_response :see_other
      end
      comment = Comment.last
      assert_equal users(:one), comment.user
      assert_equal @project, comment.project
      follow_redirect!
      assert_response :success
      assert_select "#comment-#{comment.id}", text: /Review note #{index}/
      get studio_project_path(@studio, @project)
      assert_select ".project-activity .activity-excerpt", text: "Review note #{index}"
      assert_select ".project-activity a[href*='comment-#{comment.id}']"
      get studio_project_comments_path(@studio, @project, **subject)
      assert_response :success
      assert_select ".comment-body", text: /Review note #{index}/
      get studio_path(@studio)
      assert_select ".activity-excerpt", text: "Review note #{index}"
    end
    events = StudioActivity.for(@studio, project: @project).select(&:comment)
    assert_equal [ "Review note 2", "Review note 1", "Review note 0" ], events.map(&:excerpt)
    assert_difference "Comment.count", -1 do
      delete studio_project_artifact_path(@studio, @project, file)
    end
    assert_not StudioActivity.for(@studio, project: @project).any? { |event| event.excerpt == "Review note 2" }
  ensure
    file&.file&.blob&.delete if file&.file&.attached?
  end

  test "invalid comments retain input and html is escaped" do
    path = studio_project_comments_path(@studio, @project, task_id: @task.id)
    [ " ", "a" * 4001 ].each do |body|
      assert_no_difference "Comment.count" do
        post path, params: { comment: { body: body } }
        assert_response :unprocessable_entity
        assert_select "[role='alert']"
      end
    end
    post path, params: { comment: { body: "<script>alert('bad')</script>" } }
    follow_redirect!
    assert_select ".comment-body script", count: 0
    assert_select ".comment-body", text: /<script>/
  end

  test "comments cannot cross projects studios or guest permissions" do
    other = @studio.projects.create!(title: "Other project")
    foreign = Studio.create!(name: "Private").projects.create!(title: "Secret")
    [ { task_id: other.tasks.create!(title: "Other").id },
      { artifact_id: other.artifacts.create!(url: "https://example.com/private").id },
      { task_id: foreign.tasks.create!(title: "Secret").id },
      { task_id: @task.id, artifact_id: @link.id }, {} ].each do |subject|
      path = studio_project_comments_path(@studio, @project, **subject)
      get path
      assert_response :not_found
      assert_no_difference "Comment.count" do
        post path, params: { comment: { body: "Invalid access" } }
        assert_response :not_found
      end
    end
    assert_not Comment.new(project: other, commentable: @task, user: users(:one), body: "Wrong project").valid?
    person = @studio.people.create!(name: "Guest", email_address: "guest@example.test")
    engagement = @project.engagements.create!(person: person, role: "Guest", access_until: 1.day.from_now)
    reference = engagement.artifacts.create!(url: "https://example.com/guest")
    get studio_project_comments_path(@studio, @project, artifact_id: reference.id)
    assert_response :not_found
    guest = open_session
    guest.post guest_invitation_path, params: { token: engagement.issue! }
    guest.get studio_project_comments_path(@studio, @project, task_id: @task.id)
    assert_equal 302, guest.response.status
    guest.post studio_project_comments_path(@studio, @project, task_id: @task.id), params: { comment: { body: "Guest comment" } }
    assert_equal 302, guest.response.status
    sign_in_as users(:two)
    get studio_project_comments_path(@studio, @project, task_id: @task.id)
    assert_response :not_found
    post studio_project_comments_path(@studio, @project, artifact_id: @link.id), params: { comment: { body: "Other studio" } }
    assert_response :not_found
  end
end
