require "test_helper"

# @covers PROJECT_WORK.structure
class TaskReadTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @studio = Studio.create!(name: "Comment cursors")
    @studio.memberships.create!(user: @user)
    @studio.memberships.create!(user: users(:two))
    @project = @studio.projects.create!(title: "Read state")
    @task = @project.tasks.create!(title: "Review")
  end

  test "summaries exclude own comments and respect read boundaries in two queries" do
    time = Time.current.change(usec: 0)
    @task.comments.create!(project: @project, user: @user, body: "Own", created_at: time)
    @task.comments.create!(project: @project, user: users(:two), body: "Other", created_at: time)
    empty = @project.tasks.create!(title: "Empty")
    summaries = nil
    assert_queries_count(2) { summaries = Task.comment_summaries_for([ @task, empty ], @user) }
    assert_equal({ total: 2, unread: 1 }, summaries[@task.id])
    assert_equal({ total: 0, unread: 0 }, summaries[empty.id])
    TaskRead.mark_read!(user: @user, task: @task, time: time)
    assert_equal 0, Task.comment_summaries_for([ @task ], @user)[@task.id][:unread]
    @task.comments.create!(project: @project, user: users(:two), body: "Later", created_at: time + 1.second)
    assert_equal 1, Task.comment_summaries_for([ @task ], @user)[@task.id][:unread]
  end

  test "cursor never moves backwards and task comment notifications are cleared only for this reader" do
    comment = @task.comments.create!(project: @project, user: users(:two), body: "Read this")
    notice = Notification.create!(studio: @studio, user: @user, source: comment, event_key: "comment-read", label: "Comment")
    other = Notification.create!(studio: @studio, user: users(:two), source: comment, event_key: "comment-read", label: "Comment")
    time = Time.current
    TaskRead.mark_read!(user: @user, task: @task, time: time)
    TaskRead.mark_read!(user: @user, task: @task, time: time - 1.hour)
    assert_in_delta time.to_f, TaskRead.find_by!(user: @user, task: @task).last_read_at.to_f, 0.001
    assert_not_nil notice.reload.read_at
    assert_nil other.reload.read_at
    assert_equal 1, TaskRead.where(user: @user, task: @task).count
  end
end
