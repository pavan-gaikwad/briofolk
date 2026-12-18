# @covers PM_ASSISTANT.policy
# @covers PM_ASSISTANT.scope
require "test_helper"

class PmAgentToolsTest < ActiveSupport::TestCase
  include PmAgent::Errors

  setup do
    @user = users(:one)
    @studio = Studio.create!(name: "Studio")
    @studio.memberships.create!(user: @user)
    @thread = @studio.pm_assistant_threads.create!(user: @user)
    @project = @studio.projects.create!(title: "Website", budget_amount: 98765)
    @context = context
  end

  def context(**options)
    PmAgent::Context.new(**{ studio: @studio, user: @user, thread: @thread }.merge(options))
  end

  def execute(name, **args)
    PmAgent::ToolRegistry.execute(name, context: @context, arguments: args)
  end

  def confirm(card)
    data = @thread.verify_and_consume_confirmation!(card.token)
    assert_equal card.tool_name, data.fetch("tool_name")
    PmAgent::ToolRegistry.execute(data.fetch("tool_name"), context: @context, arguments: data.fetch("arguments"), confirmed: true)
  end

  def run_tool(name, **args) = execute(name, project_id: @project.public_id, **args)
  def create_tasks(*rows) = run_tool("create_or_edit_tasks", tasks: rows)
  def task_ref(task) = { task_id: task.public_id, lock_version: task.lock_version }

  test "guests, non-members, another member's thread and revoked members cannot run tools" do
    [ GuestSession.new, users(:two), nil ].each { |user| assert_raises(TerminalError) { context(user: user) } }
    @studio.memberships.create!(user: users(:two))
    assert_raises(TerminalError) { context(user: users(:two)) }
    @studio.memberships.find_by!(user: @user).destroy!
    assert_raises(TerminalError) { execute("inspect_workspace") }
  end

  test "lookups and workspace search never identify inaccessible projects or nested tasks" do
    hidden = @studio.projects.create!(title: "Secret", visibility: "private")
    foreign = Studio.create!(name: "Elsewhere").projects.create!(title: "Secret foreign")
    [ hidden, foreign ].each do |project|
      task = project.tasks.create!(title: "Secret task")
      [ project.id, project.public_id, project.to_param, "missing" ].each do |id|
        error = assert_raises(TerminalError) { execute("inspect_project", project_id: id) }
        assert_equal "Resource unavailable", error.message
      end
      assert_raises(TerminalError) { create_tasks(task_ref(task).merge(title: "Forged")) }
    end
    assert_empty execute("inspect_workspace", query: "Secret")[:results]
    assert_equal [ @project.public_id ], execute("inspect_workspace")[:projects].pluck(:public_id)
    assert_raises(RetryableError) { execute("inspect_workspace", studio_id: foreign.studio_id) }
  end

  test "inspections use explicit financial and conversation safe projections" do
    @project.tasks.create!(title: "Open")
    [ execute("inspect_workspace"), run_tool("inspect_project"), execute("inspect_workspace", query: "Website") ].each do |output|
      assert_no_match(/money|budget|settlement|agreed_amount|98765|conversations/i, output.to_json)
      assert_equal false, output[:mutated]
    end
  end

  test "keyword discovery returns closed schemas and focus promotes task edits" do
    assert_equal %w[search_tools inspect_workspace inspect_project], PmAgent::ToolRegistry.eager(context: @context).pluck(:name)
    %i[project_id task_id].each do |key|
      assert_includes PmAgent::ToolRegistry.eager(context: context(focus: { key => "focus" })).pluck(:name), "create_or_edit_tasks"
    end
    schema = execute("search_tools", query: "board post")[:tools].find { |t| t[:name] == "draft_board_post" }
    assert_equal false, schema.dig(:parameters, :additionalProperties)
    assert_equal 10, execute("search_tools", query: "")[:tools].size
  end

  test "task creation and edit attribute assignment and date history to the actor, preserving Current" do
    person = @studio.people.find_by!(user: @user)
    Current.set(session: Session.new(user: users(:two))) do
      result = create_tasks(title: "Ship", assignee_id: person.public_id, target_on: "2026-12-12", subtasks: [ "Check" ])
      assert result[:mutated]
      task = @project.tasks.find_by!(public_id: result[:items].sole[:public_id])
      assert_equal @user.id, task.created_by_id
      assert_equal @user.id, task.assigned_by_id
      assert_equal @user, task.date_changes.sole.user
      assert_equal "Check", task.subtasks.sole.title
      create_tasks(task_ref(task).merge(target_on: "2026-12-13"))
      assert_equal @user, task.date_changes.order(:id).last.user
      assert_raises(RetryableError) { create_tasks(task_ref(task).merge(title: "Stale")) }
      assert_equal users(:two), Current.user
    end
  end

  test "invalid or stale batches roll back without a card or partial write" do
    task = @project.tasks.create!(title: "First")
    [ { target_on: "2026-02-30" }, { assignee_id: "missing" }, { visible_to_clients: true }, { visible_to_clients: "true" } ].each do |bad|
      assert_raises(RetryableError) { create_tasks({ title: "Good" }, { title: "Invalid" }.merge(bad)) }
      assert_equal 1, @project.tasks.count
    end
    assert_raises(RetryableError) { create_tasks(task_ref(task).merge(visible_to_clients: false)) }
    assert_raises(RetryableError) { run_tool("draft_board_post", title: "Hello", body: "Text", visible_to_clients: true) }
    assert_nil @thread.reload.pending_confirmation
  end

  test "client-visible task and board post validate before prompting and recheck settings at confirmation" do
    @studio.update!(client_item_visibility_enabled: true)
    assert_raises(RetryableError) { create_tasks(title: "", visible_to_clients: true) }
    assert_nil @thread.reload.pending_confirmation
    card = assert_raises(ConfirmationRequired) { create_tasks(title: "Shared task", visible_to_clients: true) }
    assert_empty @project.tasks
    confirm(card)
    assert @project.tasks.sole.visible_to_clients?
    args = { title: "Post", body: "News", visible_to_clients: true }
    card = assert_raises(ConfirmationRequired) { run_tool("draft_board_post", **args) }
    @studio.update!(client_item_visibility_enabled: false)
    assert_raises(RetryableError) { confirm(card) }
    assert_empty @project.board_posts
    @studio.update!(client_item_visibility_enabled: true)
    confirm(assert_raises(ConfirmationRequired) { run_tool("draft_board_post", **args) })
    assert @project.board_posts.sole.visible_to_clients?
    run_tool("draft_board_post", title: "Internal", body: "News")
    refute @project.board_posts.find_by!(title: "Internal").visible_to_clients?
    assert_raises(RetryableError) { run_tool("draft_board_post", **args, confirmed: true) }
  end

  test "task soft deletion, project archive and checklist deletion require confirmation" do
    task = @project.tasks.create!(title: "Task")
    sub = task.subtasks.create!(title: "Check")
    card = assert_raises(ConfirmationRequired) do
      run_tool("manage_subtasks", task_id: task.id, subtask_id: sub.id, lock_version: @project.lock_version, action: "delete")
    end
    assert Subtask.exists?(sub.id)
    confirm(card)
    refute Subtask.exists?(sub.id)
    card = assert_raises(ConfirmationRequired) { run_tool("delete_or_archive_work", kind: "task", id: task.id, lock_version: task.lock_version) }
    assert Task.exists?(task.id)
    confirm(card)
    assert_predicate Task.unscoped.find(task.id), :deleted_at?
    card = assert_raises(ConfirmationRequired) do
      run_tool("delete_or_archive_work", kind: "project", status: "archived", lock_version: @project.reload.lock_version)
    end
    confirm(card)
    assert_equal "archived", @project.reload.status
  end

  test "bulk dates and bulk edits confirm above ten and stale confirmations do not partially execute" do
    tasks = 11.times.map { |i| @project.tasks.create!(title: "Task #{i}", target_on: Date.new(2026, 12, 10), plan_actor: @user) }
    shift = -> { run_tool("move_or_reorder_tasks", action: "shift", days: 2, tasks: tasks.map { |t| task_ref(t.reload) }) }
    card = assert_raises(ConfirmationRequired, &shift)
    tasks.last.update!(title: "A newer edit")
    assert_raises(RetryableError) { confirm(card) }
    assert_equal [ Date.new(2026, 12, 10) ], @project.tasks.reorder(nil).distinct.pluck(:target_on)
    confirm(assert_raises(ConfirmationRequired, &shift))
    assert_equal [ Date.new(2026, 12, 12) ], @project.tasks.reorder(nil).distinct.pluck(:target_on)
    edit = ->(rows) { create_tasks(*rows.map { |t| task_ref(t.reload).merge(status: "in_progress") }) }
    assert edit.call(tasks.take(10))[:mutated]
    confirm(assert_raises(ConfirmationRequired) { edit.call(tasks) })
    assert_equal 11, @project.tasks.where(status: "in_progress").count
  end

  test "phase, task movement, completion, dependency and decision tools use scoped domain models" do
    phase = run_tool("manage_phases", title: "Planning")[:items].sole
    run_tool("manage_phases", phase_id: phase[:public_id], lock_version: phase[:lock_version], status: "active")
    a, b = %w[First Second].map { |title| @project.tasks.create!(title: title) }
    run_tool("move_or_reorder_tasks", action: "move", tasks: [ task_ref(a) ], phase_id: phase[:public_id])
    assert_equal phase[:public_id], a.reload.phase.public_id
    run_tool("complete_or_reopen_tasks", tasks: [ task_ref(a).merge(status: "done") ])
    assert_equal "done", a.reload.status
    dep = run_tool("manage_dependencies", action: "add", prerequisite: { kind: "tasks", id: a.id }, dependent: { kind: "tasks", id: b.id })[:items].sole
    assert_equal dep, run_tool("manage_dependencies", action: "list")[:items].sole
    run_tool("manage_dependencies", action: "remove", id: dep[:public_id], lock_version: dep[:lock_version])
    assert_empty run_tool("manage_dependencies", action: "list")[:items]
    run_tool("record_decision", statement: "Use Rails")
    assert_equal @user, @project.decisions.sole.user
  end

  test "instantiate an available template" do
    t = @studio.templates.create!(name: "Starter", key: "starter", category: "Studio", structure: { phases: [ "Design" ], milestones: [], deliverables: [] })
    assert_includes execute("create_project_from_template", action: "list")[:items].pluck(:public_id), t.public_id
    execute("create_project_from_template", action: "create", template_id: t.public_id, title: "New")
    assert_equal "Design", @studio.projects.find_by!(title: "New").phases.sole.title
  end

  test "an ordinary member cannot request or confirm removal of another author's board post" do
    post = @project.board_posts.create!(user: @user, title: "PM update", body: "Progress")
    member = users(:two)
    @studio.memberships.create!(user: member)
    member_context = context(user: member, thread: @studio.pm_assistant_threads.create!(user: member))
    args = { project_id: @project.id, kind: "board_post", id: post.public_id, lock_version: post.lock_version }
    [ false, true ].each do |confirmed|
      assert_raises(TerminalError) do
        PmAgent::ToolRegistry.execute("delete_or_archive_work", context: member_context, arguments: args, confirmed: confirmed)
      end
    end
    confirm(assert_raises(ConfirmationRequired) { execute("delete_or_archive_work", **args) })
    refute BoardPost.exists?(post.id)
  end

  test "a failed tool rolls back an earlier row even when the caller rescues inside a transaction" do
    a, b = %w[A B].map { |title| @project.tasks.create!(title: title) }
    ActiveRecord::Base.transaction do
      assert_raises(RetryableError) do
        run_tool("complete_or_reopen_tasks", tasks: [ task_ref(a).merge(status: "done"), task_ref(b).merge(status: "done", lock_version: 99) ])
      end
      assert_equal "todo", a.reload.status
    end
  end

  test "checklists share the project revision with the UI and task filters honor phase and assignee" do
    phase = @project.phases.create!(title: "Design")
    person = @studio.people.find_by!(user: @user)
    create_tasks(title: "Design brief", phase_id: phase.id, assignee_id: person.id, target_on: @studio.today.yesterday.iso8601)
    create_tasks(title: "Elsewhere")
    task = @project.tasks.find_by!(title: "Design brief")
    filtered = run_tool("inspect_project", phase_id: phase.id, assignee_id: person.id, overdue: true, status: "todo")
    assert_equal [ task.public_id ], filtered[:tasks].pluck(:public_id)
    args = { task_id: task.id, lock_version: @project.reload.lock_version }
    sub = run_tool("manage_subtasks", **args, action: "add", title: "Review")
    assert_raises(RetryableError) { run_tool("manage_subtasks", **args, subtask_id: sub[:subtask_id], action: "delete") }
    run_tool("manage_subtasks", **args.merge(lock_version: sub[:project_lock_version]), subtask_id: sub[:subtask_id], action: "toggle")
    assert task.subtasks.sole.done?
  end

  test "dependencies cannot reveal or remove an edge to inaccessible work" do
    hidden = @studio.projects.create!(title: "Hidden", visibility: "private")
    source = hidden.tasks.create!(title: "Secret")
    target = @project.tasks.create!(title: "Public")
    edge = WorkDependency.create!(studio: @studio, user: @user, prerequisite: source, dependent: target)
    assert_empty run_tool("manage_dependencies", action: "list")[:items]
    assert_raises(TerminalError) { run_tool("manage_dependencies", action: "remove", id: edge.public_id, lock_version: @project.lock_version) }
    assert_raises(TerminalError) do
      run_tool("manage_dependencies", action: "add", prerequisite: { project_id: hidden.id, kind: "tasks", id: source.id },
        dependent: { kind: "tasks", id: target.id })
    end
    assert_nil edge.reload.removed_at
  end
end
