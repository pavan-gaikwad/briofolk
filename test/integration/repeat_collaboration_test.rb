require "test_helper"

class RepeatCollaborationTest < ActionDispatch::IntegrationTest
  setup do
    @owner, @member = users(:one), users(:two)
    @studio = Studio.create!(name: "Repeat Studio")
    @owner_membership = @studio.memberships.create!(user: @owner)
    @membership = @studio.memberships.create!(user: @member)
    @project = @studio.projects.create!(title: "Real project")
    @person = @studio.people.create!(name: "Guest", email_address: "return@example.test")
    @guest = @project.engagements.create!(person: @person, role: "Vocalist", access_until: 30.days.from_now)
    @guest.accept!(@guest.issue!)
    @work = @project.deliverables.create!(title: "Take")
    @guest.deliverables << @work
    @client = @project.engagements.create!(person: @studio.people.create!(name: "Client", email_address: "client@example.test"), role: "Client", kind: "client", access_until: 30.days.from_now)
    @client.accept!(@client.issue!)
    @client.deliverables << @work
    ActionMailer::Base.deliveries.clear
    Current.reset
  end

  # @covers REPEAT_COLLABORATION.team
  test "owner controls shared administration while members retain work and personal settings" do
    assert @owner_membership.owner?
    assert_not @membership.owner?
    sign_in_as @member
    get edit_studio_path(@studio)
    assert_response :success
    assert_select "button", text: "Leave studio"
    assert_select "input[name='studio[name]']", count: 0
    patch studio_path(@studio), params: { studio: { name: "Stolen" } }
    assert_response :forbidden
    post studio_invitations_path(@studio), params: { invitation: { email_address: "new@example.test" } }
    assert_response :forbidden
    patch studio_identity_path(@studio, kind: "studio"), params: { identity: { address: "" } }
    assert_response :forbidden
    patch studio_identity_path(@studio, kind: "personal"), params: { identity: { display_name: "My name", address: "" } }
    assert_response :redirect
    assert_equal "My name", @membership.reload.name
    delete studio_membership_path(@studio, @owner_membership)
    assert_response :forbidden
    patch transfer_studio_membership_path(@studio, @owner_membership)
    assert_response :forbidden
    get work_studio_project_path(@studio, @project)
    assert_response :success
    assert_equal "Repeat Studio", @studio.reload.name
  end

  test "handover owner exit and offboarding preserve history and revoke access" do
    member_person = @studio.people.find_by!(user: @member)
    unfinished = @project.tasks.create!(title: "Do it", assignee: member_person)
    completed = @project.tasks.create!(title: "Did it", assignee: member_person, status: "done")
    message = @guest.conversation.messages.create!(user: @member, body: "Keep this history")
    artifact = @guest.artifacts.create!(url: "https://example.test/reference")
    other = Studio.create!(name: "Other membership")
    other.memberships.create!(user: @member)
    sign_in_as @owner
    delete studio_membership_path(@studio, @owner_membership)
    assert_response :unprocessable_entity
    assert_match /Transfer ownership/, response.body
    delete studio_membership_path(@studio, @membership)
    assert_response :redirect
    assert_nil unfinished.reload.assignee_id
    assert_equal member_person.id, completed.reload.assignee_id
    assert_equal @member.id, message.reload.user_id
    sign_in_as @member
    get studio_path(@studio)
    assert_response :not_found
    get artifact_path(artifact)
    assert_response :not_found
    get studio_path(other)
    assert_response :success
    sign_in_as @owner
    new_member = @studio.memberships.create!(user: @member)
    patch transfer_studio_membership_path(@studio, new_member)
    assert_response :redirect
    assert @studio.owner?(@member)
    assert_not @studio.owner?(@owner)
    assert_equal 1, @studio.memberships.where(role: "owner").count
    delete studio_membership_path(@studio, @owner_membership)
    assert_redirected_to studios_path
    get studio_path(@studio)
    assert_response :not_found
    assert_equal 1, @studio.memberships.count
  end

  test "foreign team targets do not mutate and pending invitations are revoked on exit" do
    other = Studio.create!(name: "Elsewhere")
    foreign = other.memberships.create!(user: @owner)
    sign_in_as @owner
    patch transfer_studio_membership_path(@studio, foreign)
    assert_response :not_found
    delete studio_membership_path(@studio, foreign)
    assert_response :not_found
    # A second address invited before its recipient became a member must not restore access.
    identity = @membership.create_email_identity!(address: "work@example.test", requested_by: @member)
    identity.update!(verified_at: Time.current)
    invitation = @studio.invitations.create!(email_address: "work@example.test", token_digest: "digest", expires_at: 1.day.from_now)
    delete studio_membership_path(@studio, @membership)
    assert_response :redirect
    assert invitation.reload.revoked_at
  end

  # @covers REPEAT_COLLABORATION.return
  test "guest return emails active accepted rooms and consumes links without revoking existing sessions" do
    existing_id = @guest.guest_sessions.first.id
    other = @project.engagements.create!(person: @person, role: "Second room", access_until: 2.days.from_now)
    other.accept!(other.issue!)
    never = @project.engagements.create!(person: @person, role: "Never accepted", access_until: 2.days.from_now)
    assert_emails 1 do
      post guest_return_path, params: { email_address: " RETURN@example.test " }
    end
    assert_redirected_to new_guest_return_path
    body = ActionMailer::Base.deliveries.last.body.to_s
    assert_includes body, "Second room"
    assert_not_includes body, "Never accepted"
    assert_equal 0, never.guest_return_links.count
    token = body.match(/token=([^\s]+)/)[1]
    2.times { get guest_return_path(token: token); assert_response :success }
    assert_difference "GuestSession.count", 1 do
      patch guest_return_path, params: { token: token }
      assert_redirected_to guest_room_path
    end
    assert GuestSession.exists?(existing_id)
    get guest_room_path
    assert_response :success
    patch guest_return_path, params: { token: token }
    assert_response :not_found
    delete guest_room_path
    assert_redirected_to new_guest_return_path
  end

  test "return links respect expiry closure resend and generic unknown confirmations" do
    %w[missing@example.test not-an-email].each do |email|
      assert_no_emails { post guest_return_path, params: { email_address: email } }
      assert_equal GuestReturnsController::CONFIRMATION, flash[:notice]
    end
    token = GuestReturnLink.issue_for(@guest)
    travel 16.minutes do
      patch guest_return_path, params: { token: token }
      assert_response :not_found
    end
    token = GuestReturnLink.issue_for(@guest)
    @guest.issue!
    patch guest_return_path, params: { token: token }
    assert_response :not_found
    @guest.accept!(@guest.issue!)
    token = GuestReturnLink.issue_for(@guest)
    @guest.close!
    patch guest_return_path, params: { token: token }
    assert_response :not_found
    assert_no_emails { post guest_return_path, params: { email_address: @person.email_address } }
    assert_equal GuestReturnsController::CONFIRMATION, flash[:notice]
  end

  test "guest return is throttled and failed mail does not terminate existing sessions" do
    3.times { post guest_return_path, params: { email_address: @person.email_address } }
    assert_no_emails { post guest_return_path, params: { email_address: @person.email_address } }
    assert_equal GuestReturnsController::CONFIRMATION, flash[:notice]
    Rails.cache.clear
    old_sessions = @guest.guest_sessions.count
    delivery = Object.new
    def delivery.deliver_now = raise(IOError, "provider failed")
    with_failed_mail(GuestMailer, :return_access, delivery) do
      post guest_return_path, params: { email_address: @person.email_address }
    end
    assert_equal GuestReturnsController::CONFIRMATION, flash[:notice]
    assert_equal old_sessions, @guest.guest_sessions.count
  end

  # @covers REPEAT_COLLABORATION.notifications
  test "messages submission reviews and assignments alert only their intended recipients" do
    message = @guest.conversation.messages.create!(user: @owner, body: "Private draft")
    notes = Notification.where(source: message)
    assert_equal [ @member.id ], notes.where.not(user_id: nil).pluck(:user_id)
    assert_equal [ @guest.id ], notes.where.not(engagement_id: nil).pluck(:engagement_id)
    submission = @work.submit!({ engagement: @guest }, artifacts: [ Artifact.new(url: "https://example.test/take") ])
    assert_equal [ @owner.id, @member.id ].sort, Notification.where(source: submission).where.not(user_id: nil).pluck(:user_id).sort
    assert_equal [ @client.id ], Notification.where(source: submission).where.not(engagement_id: nil).pluck(:engagement_id)
    review = @work.review!(submission, engagement: @client, outcome: "approved", body: "")
    assert_equal [ @guest.id ], Notification.where(source: review).where.not(engagement_id: nil).pluck(:engagement_id)
    assert_no_difference "Notification.count" do
      @work.review!(submission, engagement: @client, outcome: "approved", body: "")
    end
    Current.session = @owner.sessions.create!
    task = @project.tasks.create!(title: "Assigned", assignee: @studio.people.find_by!(user: @member))
    assert_equal [ @member.id ], Notification.where(source: task).pluck(:user_id)
    assert_difference "Notification.count", 1 do
      task.update!(assignee: @person)
    end
    note = Notification.for_guest(@guest).find_by!(source: task)
    assert_equal "Task assigned to you", note.label
    assert_equal guest_room_path(anchor: "guest-tasks"), note.destination
    assert note.email_enabled?
    @client.close!
    assert_no_difference "Notification.count" do
      task.update!(title: "Still assigned")
      task.update!(assignee: @client.person)
    end
    assert_not Notification.for_guest(@guest).exists?(note.id)
    dual_guest = @project.engagements.create!(person: @studio.people.find_by!(user: @member), role: "Guest part", access_until: 1.day.from_now)
    dual_guest.accept!(dual_guest.issue!)
    own_guest_message = dual_guest.conversation.messages.create!(engagement: dual_guest, body: "My own guest message")
    assert_equal [ @owner.id ], Notification.where(source: own_guest_message).pluck(:user_id)
    assert_no_difference "Notification.count" do
      Message.transaction do
        @guest.conversation.messages.create!(user: @owner, body: "Will roll back")
        raise ActiveRecord::Rollback
      end
    end
  end

  # @covers REPEAT_COLLABORATION.delivery
  test "attention emails include safe context and recipient links" do
    @person.update!(notes: "Private guest notes", phone: "555-private")
    client = @studio.clients.create!(name: "Record label", notes: "Private client notes")
    @project.update!(client: client)
    message = @guest.conversation.messages.create!(user: @owner, body: "Secret message body")
    member_note = Notification.find_by!(source: message, user: @member)
    guest_note = Notification.find_by!(source: message, engagement: @guest)
    [ member_note, guest_note ].each do |note|
      mail = NotificationMailer.attention(note)
      assert_equal "#{note.label} · #{@project.title} · Briofolk", mail.subject
      body = mail.body.decoded
      assert_equal note.label, body.lines.first.chomp
      assert_includes body, note.context_label
      [ message.body, client.notes, @person.notes, @person.phone ].each { |secret| assert_not_includes body, secret }
      if note.user_id
        assert_includes body, "http://example.com#{note.destination}"
        assert_includes body, "http://example.com#{studio_notifications_path(@studio)}"
      else
        assert_includes body, @guest.kind_label
        assert_includes body, client.name
        assert_includes body, "http://example.com#{notifications_guest_room_path(engagement_id: @guest.id)}"
        assert_includes body, "http://example.com#{new_guest_return_path}"
      end
    end

    task = @project.tasks.create!(title: "Review the mix")
    person = @studio.people.find_by!(user: @member)
    tag = "@#{person.studio_name}"
    reference = { "field" => "body", "start" => 0, "end" => tag.length, "text" => tag, "person_id" => person.id }
    comment = task.comments.create!(project: @project, user: @owner, body: "#{tag} Secret comment body", mention_references: [ reference ])
    mail = NotificationMailer.attention(Notification.find_by!(source: comment, user: @member))
    assert_includes mail.body.decoded, task.title
    assert_not_includes mail.body.decoded, "Secret comment body"
    assert_not_includes mail.subject, "Secret comment body"
  end

  # @covers REPEAT_COLLABORATION.notifications
  test "member bulk read clears only visible unread items in the current studio and tab" do
    chat = Conversation.group_for(@project)
    2.times { chat.messages.create!(user: @owner, body: "@all please review", mention_ids: [ "all" ]) }
    chat.messages.create!(user: @owner, body: "Update")
    chat.messages.create!(user: @member, body: "For the owner")
    other = Studio.create!(name: "Other studio")
    other.memberships.create!(user: @member)
    other.memberships.create!(user: @owner)
    Conversation.group_for(other.projects.create!(title: "Elsewhere")).messages.create!(user: @owner, body: "Other update")
    read = Notification.for_member(@studio, @member).fyi.first!
    read.update!(read_at: 1.day.ago.change(usec: 0))
    chat.messages.create!(user: @owner, body: "Another update")
    prior_time = read.read_at
    inbox = Notification.for_member(@studio, @member)

    sign_in_as @member
    [ [ "mentions", mentions_studio_notifications_path(@studio) ], [ "fyi", studio_notifications_path(@studio) ] ].each do |scope, path|
      get path
      assert_select "form[action=?]", read_all_studio_notifications_path(@studio) do
        assert_select "button", "Mark all as read"
        assert_select "input[name=scope][value=?]", scope
      end
      selected = (scope == "mentions" ? inbox.mentions : inbox.fyi).unread.ids
      assert_predicate selected, :present?
      assert_changes -> { Notification.unread.ids.sort }, to: Notification.unread.ids.sort - selected do
        patch read_all_studio_notifications_path(@studio), params: { scope: scope }
      end
      assert_response :see_other
      assert_redirected_to path
      assert_equal "All caught up.", flash[:notice]
      follow_redirect!
      assert_select "button", text: "Mark all as read", count: 0
    end
    assert_equal prior_time, read.reload.read_at
  end

  # @covers REPEAT_COLLABORATION.notifications
  test "guest bulk read clears only the selected tab in the signed-in room" do
    chat = Conversation.group_for(@project)
    chat.messages.create!(user: @owner, body: "@all review", mention_ids: [ "all" ])
    chat.messages.create!(user: @owner, body: "Update")
    patch guest_return_path, params: { token: GuestReturnLink.issue_for(@guest) }
    [ [ "fyi", notifications_guest_room_path ], [ "mentions", mentions_guest_room_path ] ].each do |scope, path|
      get path
      assert_select "form[action=?]", read_all_notifications_guest_room_path do
        assert_select "input[name=scope][value=?]", scope
        assert_select "button", "Mark all as read"
      end
      inbox = Notification.for_guest(@guest)
      selected = (scope == "mentions" ? inbox.mentions : inbox.fyi).unread.ids
      assert_predicate selected, :present?
      assert_changes -> { Notification.unread.ids.sort }, to: Notification.unread.ids.sort - selected do
        patch read_all_notifications_guest_room_path, params: { scope: scope }
      end
      assert_response :see_other
      assert_redirected_to path
      assert_equal "All caught up.", flash[:notice]
      follow_redirect!
      assert_select "button", text: "Mark all as read", count: 0
    end
  end

  # @covers REPEAT_COLLABORATION.notifications
  test "closed and expired guest rooms reject bulk read" do
    @guest.conversation.messages.create!(user: @owner, body: "Pending")
    patch guest_return_path, params: { token: GuestReturnLink.issue_for(@guest) }
    travel_to(@guest.access_until + 1.minute) do
      assert_no_changes -> { Notification.unread.ids.sort } do
        patch read_all_notifications_guest_room_path
        assert_response :not_found
      end
    end
    @guest.close!
    assert_no_changes -> { Notification.unread.ids.sort } do
      patch read_all_notifications_guest_room_path
      assert_response :not_found
    end
  end

  test "inboxes isolate recipients allow read and mute and paginate" do
    message = @guest.conversation.messages.create!(user: @owner, body: "Update")
    own = Notification.find_by!(source: message, user: @member)
    guest_note = Notification.find_by!(source: message, engagement: @guest)
    sign_in_as @member
    get studio_notifications_path(@studio)
    assert_response :success
    assert_match /1 unread/, response.body
    patch studio_notification_path(@studio, guest_note)
    assert_response :not_found
    patch studio_notification_path(@studio, own)
    assert_response :redirect
    assert own.reload.read_at
    patch preferences_studio_notifications_path(@studio), params: { email_notifications: "0" }
    assert_not @membership.reload.email_notifications?
    patch preferences_studio_notifications_path(@studio), params: { email_notifications: "banana" }
    assert_response :unprocessable_entity
    31.times { @guest.conversation.messages.create!(user: @owner, body: "Another") }
    get studio_notifications_path(@studio)
    assert_select "button", text: "Open update", count: 30
    assert_select "a", text: "Older notifications"
    first_page_last = Notification.for_member(@studio, @member).order(id: :desc).offset(29).first
    get studio_notifications_path(@studio, before: first_page_last.id)
    assert_select "button", text: "Open update", count: 2
    guest = open_session
    token = GuestReturnLink.issue_for(@guest)
    guest.patch guest_return_path, params: { token: token }
    guest.get notifications_guest_room_path
    assert_equal 200, guest.response.status
    guest.patch notification_guest_room_path, params: { notification_id: own.id }
    assert_equal 404, guest.response.status
    guest.patch preferences_guest_room_path, params: { email_notifications: "0" }
    assert_not @guest.reload.email_notifications?
    guest.patch notification_guest_room_path, params: { notification_id: guest_note.id }
    assert guest_note.reload.read_at
    guest.get notifications_guest_room_path(engagement_id: @client.id)
    assert_equal 404, guest.response.status
    @guest.issue!
    guest.get guest_room_path
    assert_equal 404, guest.response.status
    assert_not_includes guest.response.body, "Notifications ("
  end

  # @covers REPEAT_COLLABORATION.delivery
  test "worker retries mail and suppresses unread preference permission and assignment changes" do
    message = @guest.conversation.messages.create!(user: @owner, body: "Secret body not emailed")
    note = Notification.find_by!(source: message, user: @member)
    delivery = Object.new
    def delivery.deliver_now = raise(IOError, "failed")
    with_failed_mail(NotificationMailer, :attention, delivery) { Notification.deliver_pending }
    assert_equal 1, note.reload.attempts
    assert_nil note.delivered_at
    assert_operator note.retry_at, :>, Time.current
    travel 2.minutes do
      assert_emails(2) { Notification.deliver_pending }
      assert note.reload.delivered_at
      assert_not_includes ActionMailer::Base.deliveries.last.body.to_s, "Secret body"
      assert_no_emails { Notification.deliver_pending }
    end
    @membership.update!(email_notifications: false)
    @guest.update!(email_notifications: false)
    muted = @guest.conversation.messages.create!(user: @owner, body: "Muted")
    assert_no_emails { Notification.deliver_pending }
    assert Notification.where(source: muted).all?(&:suppressed_at)
    @membership.update!(email_notifications: true)
    @guest.update!(email_notifications: true)
    removed = @guest.conversation.messages.create!(user: @owner, body: "Removed")
    @studio.remove_member!(actor: @owner, membership_id: @membership.id)
    @guest.close!
    assert_no_emails { Notification.deliver_pending }
    assert Notification.where(source: removed).all?(&:suppressed_at)
  end

  # @covers REPEAT_COLLABORATION.delivery
  test "worker suppresses pending guest task assignments after unassignment or completion" do
    removed = @project.tasks.create!(title: "Removed assignment", assignee: @person)
    completed = @project.tasks.create!(title: "Completed assignment", assignee: @person)
    removed.update!(assignee: nil)
    completed.update!(status: "done")
    assert_no_difference "ActionMailer::Base.deliveries.size" do
      Notification.deliver_pending
    end
    [ removed, completed ].each do |task|
      assert Notification.find_by!(source: task, engagement: @guest).suppressed_at
    end
  end

  test "unsharing work hides queued alerts and read or reassigned alerts do not send" do
    submission = @work.submit!({ user: @owner }, artifacts: [ Artifact.new(url: "https://example.test/take") ])
    client_note = Notification.find_by!(source: submission, engagement: @client)
    @client.deliverables.clear
    assert_not Notification.for_guest(@client).exists?(client_note.id)
    Notification.where(source: submission, user: @member).update_all(read_at: Time.current)
    assert_no_emails { Notification.deliver_pending }
    assert client_note.reload.suppressed_at
    Current.session = @owner.sessions.create!
    task = @project.tasks.create!(title: "Change assignee", assignee: @studio.people.find_by!(user: @member))
    task.update!(assignee: nil)
    assert_no_emails { Notification.deliver_pending }
    assert Notification.find_by!(source: task).suppressed_at
  end

  private
    def with_failed_mail(mailer, action, delivery)
      mailer.define_singleton_method(action) { |*| delivery }
      yield
    ensure
      mailer.singleton_class.remove_method(action)
    end
end
