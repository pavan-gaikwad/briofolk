require "test_helper"

# @covers PROJECT_WORK.structure
class TaskCommentsPopoverTest < ActionDispatch::IntegrationTest
  setup do
    @studio = Studio.create!(name: "Quick comments")
    @studio.memberships.create!(user: users(:one))
    @studio.memberships.create!(user: users(:two))
    @project = @studio.projects.create!(title: "Thread")
    @task = @project.tasks.create!(title: "Review the mix")
    sign_in_as users(:one)
  end

  test "empty popover renders only the compact composer without header or empty-state filler" do
    get comments_popover_studio_project_task_path(@studio, @project, @task)
    assert_response :success
    assert_select ".popover-comment-header", count: 0
    assert_select ".popover-comment-list", count: 0
    assert_no_match(/No comments yet/, response.body)
    assert_select "textarea[placeholder='Add a comment…']", count: 1
    assert_select "button[aria-label='Post comment']", count: 1
  end

  test "popover reads the latest five chronologically and marks unread comments" do
    6.times.map { |i| @task.comments.create!(project: @project, user: users(:two), body: "Note #{i}") }
    get comments_popover_studio_project_task_path(@studio, @project, @task)
    assert_response :success
    assert_select ".popover-comment", count: 5
    assert_select ".popover-comment.is-new .popover-unread-dot", count: 5
    assert_select ".popover-comment .comment-body", text: /Note 0/, count: 0
    assert response.body.index("Note 1") < response.body.index("Note 5")
    assert_select "a", text: "All (6) →"
    assert_select "textarea[placeholder='Reply…']", count: 1
    assert_equal 0, Task.comment_summaries_for([ @task ], users(:one))[@task.id][:unread]
    assert TaskRead.exists?(task: @task, user: users(:one))
  end

  test "posting returns the updated composer and validation retains draft" do
    path = comment_studio_project_task_path(@studio, @project, @task, popover: 1)
    post path, params: { comment: { body: "Inline reply" } }
    assert_response :success
    assert_select ".comment-body", text: /Inline reply/
    assert_select "[data-comment-summary][data-total='1']"
    assert_select "textarea", text: ""
    assert_equal users(:one), @task.comments.last.user
    post path, params: { comment: { body: "x" * 4001 } }
    assert_response :unprocessable_entity
    assert_select "[role='alert']"
    assert_select "textarea", text: "x" * 4001
  end

  test "full task and standalone comments also mark read and endpoints preserve project access" do
    [ studio_project_task_path(@studio, @project, @task), studio_project_comments_path(@studio, @project, task_id: @task.to_param) ].each do |path|
      TaskRead.delete_all
      get path
      assert_response :success
      assert TaskRead.exists?(user: users(:one), task: @task)
    end
    other = @studio.projects.create!(title: "Other").tasks.create!(title: "Other")
    get comments_popover_studio_project_task_path(@studio, @project, other)
    assert_response :not_found
    sign_in_as users(:two)
    @studio.memberships.find_by!(user: users(:two)).destroy!
    get comments_popover_studio_project_task_path(@studio, @project, @task)
    assert_response :not_found
  end
end
