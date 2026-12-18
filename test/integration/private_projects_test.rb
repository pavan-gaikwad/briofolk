require "test_helper"

# @covers PRIVATE_PROJECTS.create
# @covers PRIVATE_PROJECTS.access
class PrivateProjectsTest < ActionDispatch::IntegrationTest
  setup do
    @owner = users(:one)
    @studio = Studio.create!(name: "Private Studio")
    @studio.memberships.create!(user: @owner)
    Template.install_starters!
    @blank = Template.find_by!(key: "blank", studio_id: nil)
  end

  test "STUDIO_DEFAULT_SUCCESS" do
    other = add_member("Other Member")
    sign_in_as @owner
    assert_no_difference "ProjectMembership.count" do
      post studio_projects_path(@studio), params: { template_id: @blank.id, project: { title: "Open reel" } }
    end
    assert_response :redirect
    project = @studio.projects.find_by!(title: "Open reel")
    assert_equal "studio", project.visibility
    sign_in_as other
    get studio_project_path(@studio, project)
    assert_response :success
    assert_includes response.body, "Open reel"
    sign_in_as @owner
    assert_difference "Project.count", 1 do
      post studio_projects_path(@studio), params: { template_id: @blank.id, project: { title: "Still open", member_ids: (1..101).to_a } }
    end
    assert_response :redirect
    post studio_projects_path(@studio), params: { template_id: @blank.id, project: { title: "Checkbox off", private: "1" } }
    assert_equal "studio", @studio.projects.find_by!(title: "Checkbox off").visibility
  end

  test "PRIVATE_CREATE_SUCCESS" do
    invited = add_member("Invited Member")
    outsider = add_member("Outside Member")
    sign_in_as @owner
    post studio_projects_path(@studio), params: { template_id: @blank.id, project: { title: "Quiet reel", private: "true", member_ids: [ invited.id ] } }
    assert_response :redirect
    project = @studio.projects.find_by!(title: "Quiet reel")
    assert_equal "private", project.visibility
    assert_equal [ @owner.id, invited.id ].sort, project.project_memberships.pluck(:user_id).sort
    sign_in_as outsider
    get studio_project_path(@studio, project)
    assert_response :not_found
  end

  test "CHILD_INHERITS_SUCCESS" do
    invited = add_member("Invited Member")
    extra = add_member("Extra Member")
    parent = create_private!("Parent reel", invited)
    sign_in_as @owner
    post studio_projects_path(@studio), params: { template_id: @blank.id, project: { title: "Child reel", private: "false", parent_id: parent.id, member_ids: [ extra.id, extra.id ] } }
    assert_response :redirect
    child = @studio.projects.find_by!(title: "Child reel")
    assert_equal "private", child.visibility
    assert_equal parent.project_memberships.pluck(:user_id).sort, child.project_memberships.pluck(:user_id).sort
    song = Template.find_by!(key: "song", studio_id: nil)
    post studio_projects_path(@studio), params: { template_id: Template.find_by!(key: "album", studio_id: nil).id, phase_names: "Writing", project: { title: "Private EP", private: "true", member_ids: [ invited.id ] }, children: { "0" => { template_id: song.id, title: "Song", count: "1", release_managed_by_parent: "0" } } }
    ep = @studio.projects.find_by!(title: "Private EP")
    recipe = ep.children.find_by!(title: "Song 1")
    assert_equal "private", recipe.visibility
    assert_equal ep.project_memberships.pluck(:user_id).sort, recipe.project_memberships.pluck(:user_id).sort
    post studio_projects_path(@studio), params: { template_id: @blank.id, project: { title: "Grandchild reel", parent_id: recipe.id, member_ids: [ extra.id ] } }
    grandchild = @studio.projects.find_by!(title: "Grandchild reel")
    assert_equal recipe.project_memberships.pluck(:user_id).sort, grandchild.project_memberships.pluck(:user_id).sort
  end

  test "FORGED_MEMBER_SCENARIO" do
    invited = add_member("Invited Member")
    foreign = User.create!(name: "Foreign Person", email_address: "foreign-person@example.test", password: "passwordpassword", password_confirmation: "passwordpassword")
    Studio.create!(name: "Elsewhere").memberships.create!(user: foreign)
    sign_in_as @owner
    post studio_projects_path(@studio), params: { template_id: @blank.id, project: { title: "Filtered reel", private: "true", member_ids: [ "", invited.id.to_s, invited.id.to_s, foreign.id.to_s, @owner.id.to_s ] } }
    assert_response :redirect
    project = @studio.projects.find_by!(title: "Filtered reel")
    assert_equal [ @owner.id, invited.id ].sort, project.project_memberships.pluck(:user_id).sort
    sign_in_as foreign
    get studio_project_path(@studio, project)
    assert_response :not_found
    assert_not_includes response.body, "Filtered reel"
  end

  test "VISIBILITY_LOCKED_SCENARIO" do
    project = create_studio!("Locked reel")
    sign_in_as @owner
    patch studio_project_path(@studio, project), params: { project: { title: "Renamed reel", visibility: "private" } }
    assert_response :unprocessable_entity
    assert_equal "Locked reel", project.reload.title
    assert_equal "studio", project.visibility
  end

  test "PRIVATE_TO_STUDIO_SCENARIO" do
    project = create_private!("Locked private")
    sign_in_as @owner
    patch studio_project_path(@studio, project), params: { project: { title: "Now open", visibility: "studio" } }
    assert_response :unprocessable_entity
    assert_equal "Locked private", project.reload.title
    assert_equal "private", project.visibility
  end

  test "RENAME_SUCCESS" do
    project = create_studio!("Rename reel")
    sign_in_as @owner
    patch studio_project_path(@studio, project), params: { project: { title: "Renamed reel", visibility: "studio" } }
    assert_response :redirect
    assert_equal "Renamed reel", project.reload.title
    assert_equal "studio", project.visibility
  end

  test "PARENT_UNAVAILABLE_SCENARIO" do
    outsider = add_member("Outside Member")
    project = create_private!("Hidden parent")
    sign_in_as outsider
    assert_no_difference "Project.count" do
      post studio_projects_path(@studio), params: { template_id: @blank.id, project: { title: "Should not exist", parent_id: project.id } }
      assert_response :not_found
    end
    assert_nil @studio.projects.find_by(title: "Should not exist")
  end

  test "PARENT_LOCKED_SCENARIO" do
    private_project = create_private!("Private parent")
    studio_project = create_studio!("Studio child")
    sign_in_as @owner
    patch studio_project_path(@studio, studio_project), params: { project: { title: "Moved studio", parent_id: private_project.id, visibility: "studio" } }
    assert_response :unprocessable_entity
    assert_nil studio_project.reload.parent_id
    assert_equal "Studio child", studio_project.title
    patch studio_project_path(@studio, private_project), params: { project: { title: "Moved private", parent_id: studio_project.id, visibility: "private" } }
    assert_response :unprocessable_entity
    assert_nil private_project.reload.parent_id
    assert_equal "Private parent", private_project.title
  end

  test "DETACH_SCENARIO" do
    parent = create_private!("Private parent")
    sign_in_as @owner
    post studio_projects_path(@studio), params: { template_id: @blank.id, project: { title: "Private child", parent_id: parent.id } }
    child = @studio.projects.find_by!(title: "Private child")
    patch studio_project_path(@studio, child), params: { project: { title: "Detached child", parent_id: "", visibility: "private" } }
    assert_response :unprocessable_entity
    assert_equal parent.id, child.reload.parent_id
    assert_equal "Private child", child.title
  end

  test "TOO_MANY_MEMBERS_SCENARIO" do
    sign_in_as @owner
    assert_no_difference "Project.count" do
      post studio_projects_path(@studio), params: { template_id: @blank.id, project: { title: "Too many", private: "true", member_ids: (1..101).to_a } }
      assert_response :unprocessable_entity
    end
    parent = create_private!("Private parent")
    assert_difference "Project.count", 1 do
      post studio_projects_path(@studio), params: { template_id: @blank.id, project: { title: "Child ignores list", parent_id: parent.id, member_ids: (1..101).to_a } }
    end
    assert_response :redirect
  end

  test "MEMBER_OPENS_SUCCESS" do
    invited = add_member("Invited Member")
    project = create_private!("Quiet reel", invited)
    sign_in_as invited
    get studio_path(@studio)
    assert_includes response.body, "Quiet reel"
    get studio_search_path(@studio, q: "Quiet")
    assert_includes response.body, "Quiet reel"
    get studio_project_path(@studio, project)
    assert_response :success
  end

  test "LATER_INVITE_SUCCESS" do
    invited = add_member("Invited Member")
    project = create_private!("Quiet reel")
    sign_in_as @owner
    assert_difference "ProjectMembership.count", 1 do
      post studio_project_project_memberships_path(@studio, project), params: { user_id: invited.id }
    end
    assert_response :redirect
    assert_no_difference "ProjectMembership.count" do
      post studio_project_project_memberships_path(@studio, project), params: { user_id: invited.id }
    end
    sign_in_as invited
    get studio_project_path(@studio, project)
    assert_response :success
  end

  test "REMOVE_MEMBER_SUCCESS" do
    invited = add_member("Invited Member")
    project = create_private!("Quiet reel", invited)
    membership = project.project_memberships.find_by!(user: invited)
    sign_in_as @owner
    delete studio_project_project_membership_path(@studio, project, membership)
    assert_response :redirect
    sign_in_as invited
    get studio_project_path(@studio, project)
    assert_response :not_found
    get studio_path(@studio)
    assert_not_includes response.body, "Quiet reel"
    get studio_search_path(@studio, q: "Quiet")
    assert_not_includes response.body, "Quiet reel"
    sign_in_as @owner
    get studio_project_path(@studio, project)
    assert_response :success
  end

  test "REMOVE_SELF_SUCCESS" do
    invited = add_member("Invited Member")
    project = create_private!("Quiet reel", invited)
    membership = project.project_memberships.find_by!(user: @owner)
    sign_in_as @owner
    delete studio_project_project_membership_path(@studio, project, membership)
    assert_response :redirect
    get studio_project_path(@studio, project)
    assert_response :not_found
    sign_in_as invited
    get studio_project_path(@studio, project)
    assert_response :success
  end

  test "LAST_MEMBER_SCENARIO" do
    project = create_private!("Quiet reel")
    membership = project.project_memberships.find_by!(user: @owner)
    sign_in_as @owner
    assert_no_difference "ProjectMembership.count" do
      delete studio_project_project_membership_path(@studio, project, membership)
      assert_response :unprocessable_entity
    end
  end

  test "LATER_FORGED_SCENARIO" do
    project = create_private!("Quiet reel")
    foreign = User.create!(name: "Foreign Person", email_address: "later-foreign@example.test", password: "passwordpassword", password_confirmation: "passwordpassword")
    sign_in_as @owner
    assert_no_difference "ProjectMembership.count" do
      post studio_project_project_memberships_path(@studio, project), params: { user_id: foreign.id }
      assert_response :not_found
      post studio_project_project_memberships_path(@studio, project), params: { user_id: "" }
      assert_response :not_found
    end
  end

  test "HIDDEN_SCENARIO" do
    outsider = add_member("Outside Member")
    client = @studio.clients.create!(name: "Atlas Client")
    project = create_private!("Secret reel")
    project.update!(mission: "Secret mission", client: client)
    task = project.tasks.create!(title: "Secret task", description: "Secret description")
    project.comments.create!(body: "Secret comment", user: @owner, commentable: task)
    project.decisions.create!(statement: "Secret decision", user: @owner)
    project.artifacts.create!(url: "https://example.test/secret-file")
    conversation = project.conversations.create!(title: "Secret conversation")
    conversation.messages.create!(body: "Secret message", user: @owner)
    public_project = create_studio!("Public reel")
    fee_person = @studio.people.create!(name: "Fee Person", email_address: "fee-private@example.test")
    shared_fee = project.engagements.create!(person: fee_person, role: "Shared fee", access_until: 2.days.from_now, currency: @studio.currency)
    shared_fee.engagement_projects.create!(project: public_project)
    shared_fee.money_entry.update!(title: "Secret fee", planned_amount: 80, actor: @owner, change_note: "Record the private fee")
    public_task = public_project.tasks.create!(title: "Public task")
    WorkDependency.create!(studio: @studio, prerequisite: task, dependent: public_task, user: @owner, explanation: "Secret dependency")
    sign_in_as outsider
    get studio_path(@studio)
    assert_not_includes response.body, "Secret reel"
    get studio_search_path(@studio, q: "Secret")
    assert_select "a.search-hit", count: 0
    assert_not_includes response.body, "Secret mission"
    now = StudioNow.new(@studio, viewer: outsider)
    assert_not now.groups.values.flatten.any? { |row| row[:title].to_s.include?("Secret") || row[:reasons].join.include?("Secret") }
    get studio_client_path(@studio, client)
    assert_not_includes response.body, "Secret reel"
    get new_studio_project_path(@studio, template_id: @blank.id)
    assert_select "option", text: "Secret reel", count: 0
    get new_studio_project_engagement_path(@studio, public_project)
    assert_not_includes response.body, "Secret reel"
    get studio_project_edit_work_item_path(@studio, public_project, kind: "tasks", id: public_task.id)
    assert_not_includes response.body, "Secret task"
    assert_no_difference "WorkDependency.count" do
      post studio_project_work_dependencies_path(@studio, public_project, kind: "tasks", id: public_task.id), params: { prerequisite: "tasks:#{task.id}" }
      assert_response :not_found
    end
    get new_studio_template_path(@studio, project_id: project.id)
    assert_response :not_found
    assert_no_difference "Engagement.count" do
      post studio_project_engagements_path(@studio, public_project), params: { name: "Leak", email_address: "leak-private@example.test", engagement: { role: "Leak", access_until: 2.days.from_now.iso8601 }, engagement_scope: { mode: "equal", project_ids: [ project.id ] } }
      assert_response :not_found
    end
    get studio_project_money_entries_path(@studio, public_project, scope: "contained")
    assert_not_includes response.body, "Secret fee"
    assert_not_includes response.body, "Secret reel"
    [ studio_project_path(@studio, project), work_studio_project_path(@studio, project), studio_project_money_entries_path(@studio, project), studio_project_engagements_path(@studio, project), studio_project_conversations_path(@studio, project), studio_project_artifacts_path(@studio, project) ].each do |path|
      get path
      assert_response :not_found
      assert_not_includes response.body, "Secret mission"
    end
  end

  test "OWNER_HIDDEN_SCENARIO" do
    creator = add_member("Creator Member")
    sign_in_as creator
    post studio_projects_path(@studio), params: { template_id: @blank.id, project: { title: "Owner hidden", private: "true" } }
    project = @studio.projects.find_by!(title: "Owner hidden")
    sign_in_as @owner
    get studio_path(@studio)
    assert_not_includes response.body, "Owner hidden"
    get studio_search_path(@studio, q: "Owner hidden")
    assert_select "a.search-hit", text: /Owner hidden/, count: 0
    get studio_project_path(@studio, project)
    assert_response :not_found
  end

  test "GUEST_ROOM_SUCCESS" do
    outsider = add_member("Outside Member")
    project = create_private!("Guest reel")
    person = @studio.people.create!(name: "Guest Vocal", email_address: "guest-vocal@example.test")
    engagement = project.engagements.create!(person: person, role: "Secret vocals", access_until: 1.day.from_now, currency: @studio.currency)
    guest = open_session
    guest.post guest_invitation_path, params: { token: engagement.issue! }
    guest.get guest_room_path
    assert_equal 200, guest.response.status
    assert_includes guest.response.body, "Guest reel"
    sign_in_as outsider
    get studio_project_engagement_path(@studio, project, engagement)
    assert_response :not_found
    assert_not_includes response.body, "Secret vocals"
  end

  test "STUDIO_LEAVE_DROPS_SUCCESS" do
    invited = add_member("Invited Member")
    project = create_private!("Quiet reel", invited)
    sign_in_as invited
    delete studio_membership_path(@studio, @studio.memberships.find_by!(user: invited))
    assert_response :redirect
    assert_not project.project_memberships.exists?(user: invited)
    sign_in_as @owner
    get studio_project_path(@studio, project)
    assert_response :success
  end

  test "STUDIO_LEAVE_BLOCKED_SCENARIO" do
    creator = add_member("Creator Member")
    sign_in_as creator
    post studio_projects_path(@studio), params: { template_id: @blank.id, project: { title: "Solo reel", private: "true" } }
    project = @studio.projects.find_by!(title: "Solo reel")
    membership = @studio.memberships.find_by!(user: creator)
    assert_no_difference "Membership.count" do
      delete studio_membership_path(@studio, membership)
      assert_response :unprocessable_entity
    end
    assert project.project_memberships.exists?(user: creator)
  end

  test "CHILD_PARENT_OMITTED_SUCCESS" do
    invited = add_member("Invited Member")
    parent = create_private!("Hidden parent")
    sign_in_as @owner
    post studio_projects_path(@studio), params: { template_id: @blank.id, project: { title: "Visible child", parent_id: parent.id } }
    child = @studio.projects.find_by!(title: "Visible child")
    child.project_memberships.create!(user: invited)
    sign_in_as invited
    get studio_project_path(@studio, child)
    assert_response :success
    assert_not_includes response.body, "Hidden parent"
    get studio_project_path(@studio, parent)
    assert_response :not_found
  end

  test "NOTIFY_MEMBERS_SUCCESS" do
    member = add_member("Invited Member")
    outsider = add_member("Outside Member")
    project = create_private!("Notify reel", member)
    person = @studio.people.create!(name: "Notify Guest", email_address: "notify-guest@example.test")
    engagement = project.engagements.create!(person: person, role: "Listener", access_until: 1.day.from_now, accepted_at: Time.current)
    conversation = engagement.conversation
    message = conversation.messages.create!(body: "Notify message", user: @owner)
    deliverable = project.deliverables.create!(title: "Notify cut")
    submission = deliverable.submissions.new(body: "Ready", user: @owner)
    submission.artifacts.build(url: "https://example.test/notify")
    submission.save!
    submission.create_review!(outcome: "approved", user: @owner)
    project.tasks.create!(title: "Notify task", assignee: @studio.people.find_by!(user: member))
    [ message, submission, submission.review, project.tasks.last ].each do |source|
      assert Notification.exists?(source: source, user: member)
      assert_not Notification.exists?(source: source, user: outsider)
    end
    assert Notification.exists?(source: message, engagement: engagement)
  end

  test "INBOX_CLEARED_SUCCESS" do
    member = add_member("Invited Member")
    project = create_private!("Inbox reel", member)
    conversation = project.conversations.create!(title: "Inbox room")
    message = conversation.messages.create!(body: "Inbox secret", user: @owner)
    notification = Notification.find_by!(source: message, user: member)
    sign_in_as @owner
    delete studio_project_project_membership_path(@studio, project, project.project_memberships.find_by!(user: member))
    sign_in_as member
    get studio_notifications_path(@studio)
    assert_not_includes response.body, "Inbox reel"
    assert_select "p", text: "0 unread"
    get studio_path(@studio)
    assert_not_includes response.body, "Inbox secret"
    Notification.where.not(id: notification.id).update_all(delivered_at: Time.current)
    Notification.deliver_pending
    assert notification.reload.suppressed_at
  end

  test "AUTH_SCOPE" do
    outsider = add_member("Outside Member")
    project = create_private!("Scoped reel")
    sign_in_as outsider
    get studio_project_path(@studio, project)
    assert_response :not_found
  end

  test "DERIVE_OWNERSHIP" do
    project = create_private!("Derived reel")
    foreign = User.create!(name: "Derived Foreign", email_address: "derived-foreign@example.test", password: "passwordpassword", password_confirmation: "passwordpassword")
    sign_in_as @owner
    post studio_project_project_memberships_path(@studio, project), params: { user_id: foreign.id }
    assert_response :not_found
    assert_not project.project_memberships.exists?(user: foreign)
  end

  test "CROSS_STUDIO_REJECTED" do
    foreign = User.create!(name: "Cross Foreign", email_address: "cross-foreign@example.test", password: "passwordpassword", password_confirmation: "passwordpassword")
    Studio.create!(name: "Cross Studio").memberships.create!(user: foreign)
    sign_in_as @owner
    post studio_projects_path(@studio), params: { template_id: @blank.id, project: { title: "Cross reel", private: "true", member_ids: [ foreign.id ] } }
    project = @studio.projects.find_by!(title: "Cross reel")
    assert_not project.project_memberships.exists?(user: foreign)
  end

  test "ATOMIC_WRITES" do
    project = create_studio!("Atomic reel")
    sign_in_as @owner
    patch studio_project_path(@studio, project), params: { project: { title: "Changed", visibility: "private" } }
    assert_response :unprocessable_entity
    assert_equal "Atomic reel", project.reload.title
  end

  test "SECRET_HANDLING" do
    assert_equal "[FILTERED]", ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters).filter_param("password", "secret")
    project = create_private!("Secret handling")
    sign_in_as @owner
    get studio_project_path(@studio, project)
    assert_not_includes response.body, "passwordpassword"
  end

  test "RETAIN_HISTORY" do
    invited = add_member("Invited Member")
    project = create_private!("History reel", invited)
    delete studio_project_project_membership_path(@studio, project, project.project_memberships.find_by!(user: invited))
    assert Project.exists?(project.id)
  end

  test "TEST_ISOLATION" do
    assert_includes ActiveRecord::Base.connection.current_database, "test"
  end

  private
    def add_member(name)
      user = User.create!(name: name, email_address: "#{name.parameterize}@example.test", password: "passwordpassword", password_confirmation: "passwordpassword")
      @studio.memberships.create!(user: user)
      user
    end

    def create_private!(title, *members)
      sign_in_as @owner
      post studio_projects_path(@studio), params: { template_id: @blank.id, project: { title: title, private: "true", member_ids: members.map(&:id) } }
      @studio.projects.find_by!(title: title)
    end

    def create_studio!(title)
      sign_in_as @owner
      post studio_projects_path(@studio), params: { template_id: @blank.id, project: { title: title } }
      @studio.projects.find_by!(title: title)
    end
end
