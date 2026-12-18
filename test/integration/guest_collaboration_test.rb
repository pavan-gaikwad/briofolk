require "test_helper"

class GuestCollaborationTest < ActionDispatch::IntegrationTest
  setup do
    @studio = Studio.create!(name: "Open Window")
    @studio.memberships.create!(user: users(:one))
    @project = @studio.projects.create!(title: "River", mission: "Private core intention")
    @person = @studio.people.create!(name: "Nila", email_address: "nila@example.test")
    @engagement = @project.engagements.create!(person: @person, role: "Guest vocals", brief: "A quiet vocal", access_until: 30.days.from_now, agreed_amount: "2500.00")
    @work = @project.deliverables.create!(title: "Vocal take")
    @engagement.deliverables << @work
    @other = @project.engagements.create!(person: @person, role: "Private arrangement", access_until: 30.days.from_now, terms: "Secret other terms")
    @foreign_studio = Studio.create!(name: "Private studio")
    @foreign_project = @foreign_studio.projects.create!(title: "Hidden")
    sign_in_as users(:one)
  end

  teardown do
    ActiveStorage::Blob.find_each { |blob| blob.delete }
  end

  # @covers GUEST_COLLABORATION.engagements
  # @covers GUEST_COLLABORATION.room
  test "create engagement atomically and keep guest people out of the core list" do
    get new_studio_project_engagement_path(@studio, @project)
    assert_response :success
    assert_difference "Engagement.count", 1 do
      post studio_project_engagements_path(@studio, @project), params: { name: "Aria", email_address: "aria@example.test", engagement: { role: "Client review", kind: "client", access_until: 20.days.from_now.iso8601 } }
      assert_response :redirect
    end
    follow_redirect!
    assert_select "h1", "Client review"
    assert_no_difference [ "Person.count", "Engagement.count", "Conversation.count" ] do
      post studio_project_engagements_path(@studio, @project), params: { name: "Invalid", email_address: "new@example.test", engagement: { role: "", access_until: 20.days.from_now.iso8601 } }
      assert_response :unprocessable_entity
    end
    get studio_path(@studio)
    assert_select ".people-list", text: /Nila/, count: 0
    foreign_phase = @foreign_project.phases.create!(title: "Hidden phase")
    post studio_project_engagements_path(@studio, @project), params: { person_id: @person.id, phase_id: foreign_phase.id, engagement: { role: "Wrong", access_until: 20.days.from_now.iso8601 } }
    assert_response :not_found
    %w[bad -1 1.001].each do |amount|
      patch studio_project_engagement_path(@studio, @project, @engagement), params: { engagement: { agreed_amount: amount } }
      assert_response :unprocessable_entity
    end
    patch studio_project_engagement_path(@studio, @project, @engagement), params: { engagement: { starts_on: "2026-02-30" } }
    assert_response :unprocessable_entity
    patch studio_project_engagement_path(@studio, @project, @engagement), params: { engagement: { starts_on: "2026-09-12", ends_on: "2026-09-10" } }
    assert_response :unprocessable_entity
  end

  # @covers GUEST_COLLABORATION.access
  test "invitation GET is inert acceptance one use and renewal expiry closure revoke sessions" do
    token = @engagement.issue!
    guest = open_session
    2.times { guest.get guest_invitation_path(token: token); assert_equal 200, guest.response.status }
    guest.post guest_invitation_path, params: { token: token }
    assert_equal 302, guest.response.status
    guest.get guest_room_path
    assert_equal 200, guest.response.status
    guest.post guest_invitation_path, params: { token: token }
    assert_equal 404, guest.response.status
    replacement = @engagement.issue!
    guest.get guest_room_path
    assert_equal 404, guest.response.status
    guest.post guest_invitation_path, params: { token: replacement }
    assert_equal 302, guest.response.status
    @engagement.reload.update!(access_until: 1.second.ago)
    guest.get guest_room_path
    assert_equal 404, guest.response.status
    @engagement.update!(access_until: 1.day.from_now)
    @engagement.close!
    guest.post message_guest_room_path, params: { body: "Too late" }
    assert_equal 404, guest.response.status
    assert @engagement.reload.closed_at
    get studio_project_engagement_path(@studio, @project, @engagement)
    assert_response :success
    expired = @other.issue!
    @other.update!(invite_expires_at: 1.second.ago)
    guest.post guest_invitation_path, params: { token: expired }
    assert_equal 404, guest.response.status
  end

  # @covers GUEST_COLLABORATION.sharing
  # @covers GUEST_COLLABORATION.room
  test "guest file work and conversation isolation survives hierarchy changes and share removal" do
    post reference_studio_project_engagement_path(@studio, @project, @engagement), params: { files: [ upload ] }
    assert_response :redirect
    reference = @engagement.artifacts.last
    guest = enter_guest(@engagement)
    other_guest = enter_guest(@other)
    guest.get artifact_path(reference)
    assert_equal 200, guest.response.status
    assert_equal "nosniff", guest.response.headers["X-Content-Type-Options"]
    assert_includes guest.response.headers["Content-Disposition"], "attachment"
    assert_includes guest.response.body, "first take"
    other_guest.get artifact_path(reference)
    assert_equal 404, other_guest.response.status
    guest.get "/rails/active_storage/blobs/redirect/#{reference.file.blob.signed_id}/guest-note.txt"
    assert_equal 404, guest.response.status
    core_conversation = @project.conversations.create!(title: "Core strategy")
    guest.get studio_project_conversation_path(@studio, @project, core_conversation)
    assert_equal 302, guest.response.status
    guest.get guest_room_path
    assert_not_includes guest.response.body, "Private core intention"
    assert_not_includes guest.response.body, "Secret other terms"
    guest.post submit_guest_room_path, params: { deliverable_id: @foreign_project.deliverables.create!(title: "Hidden take").id, links: "https://example.com/take" }
    assert_equal 404, guest.response.status
    guest.post submit_guest_room_path, params: { deliverable_id: @work.id, files: [ upload ] }
    assert_equal 302, guest.response.status
    artifact = @work.submissions.last.artifacts.first
    guest.get artifact_path(artifact)
    assert_equal 200, guest.response.status
    parent = @studio.projects.create!(title: "EP")
    @project.update!(parent: parent)
    guest.get guest_room_path
    assert_equal 200, guest.response.status
    assert_not_includes guest.response.body, "Core strategy"
    patch share_studio_project_engagement_path(@studio, @project, @engagement), params: { deliverable_ids: [ "" ] }
    assert_response :redirect
    guest.get artifact_path(artifact)
    assert_equal 404, guest.response.status
    @engagement.close!
    guest.get artifact_path(reference)
    assert_equal 404, guest.response.status
    get artifact_path(artifact)
    assert_response :success
    post reference_studio_project_engagement_path(@studio, @foreign_project, @engagement), params: { links: "https://example.com" }
    assert_response :not_found
  end

  # @covers GUEST_COLLABORATION.review
  test "versioned collaborator loop and client review preserve history and deduplicate approvals" do
    guest = enter_guest(@engagement)
    guest.post submit_guest_room_path, params: { deliverable_id: @work.id, links: "https://example.com/take-one", body: "First take" }
    assert_equal 302, guest.response.status
    first = @work.submissions.last
    guest.post review_guest_room_path, params: { deliverable_id: @work.id, submission_id: first.id, outcome: "approved" }
    assert_equal 404, guest.response.status
    post studio_project_review_path(@studio, @project, @work), params: { submission_id: first.id, outcome: "changes_requested", body: "" }
    assert_response :unprocessable_entity
    post studio_project_review_path(@studio, @project, @work), params: { submission_id: first.id, outcome: "changes_requested", body: "Softer ending" }
    assert_response :redirect
    guest.post submit_guest_room_path, params: { deliverable_id: @work.id, links: "https://example.com/take-two" }
    assert_equal 302, guest.response.status
    second = @work.submissions.last
    post studio_project_review_path(@studio, @project, @work), params: { submission_id: first.id, outcome: "approved" }
    assert_response :unprocessable_entity
    client = @project.engagements.create!(person: @person, role: "Client", kind: "client", access_until: 1.day.from_now)
    client.deliverables << @work
    reviewer = enter_guest(client)
    reviewer.post submit_guest_room_path, params: { deliverable_id: @work.id, links: "https://example.com/forged" }
    assert_equal 404, reviewer.response.status
    assert_difference "Decision.count", 1 do
      2.times do
        reviewer.post review_guest_room_path, params: { deliverable_id: @work.id, submission_id: second.id, outcome: "approved" }
        assert_equal 302, reviewer.response.status
      end
    end
    assert_equal "approved", @work.reload.status
    assert_equal 2, @work.submissions.count
    assert_equal "Softer ending", first.reload.review.body
    guest.post submit_guest_room_path, params: { deliverable_id: @work.id, links: "https://example.com/too-late" }
    assert_equal 422, guest.response.status
  end

  # @covers GUEST_COLLABORATION.conversations
  test "core guest messages and decision capture use scoped history" do
    guest = enter_guest(@engagement)
    guest.post message_guest_room_path, params: { body: "Keep the quiet ending", links: "https://example.com/reference" }
    assert_equal 302, guest.response.status
    conversation = @engagement.conversation
    message = conversation.messages.last
    assert_equal @engagement, message.engagement
    assert_difference "Decision.count", 1 do
      2.times do
        post decision_studio_project_conversation_path(@studio, @project, conversation), params: { message_id: message.id, statement: "Keep the quiet ending" }
        assert_response :redirect
      end
    end
    get studio_project_decisions_path(@studio, @project, q: "quiet")
    assert_response :success
    assert_select ".decision-list", text: /Keep the quiet ending/
    guest.post message_guest_room_path, params: { body: "" }
    assert_equal 422, guest.response.status
    private_conversation = @project.conversations.create!(title: "Core only")
    post decision_studio_project_conversation_path(@studio, @project, private_conversation), params: { message_id: message.id, statement: "Stolen" }
    assert_response :not_found
    post message_studio_project_conversation_path(@studio, @project, conversation), params: { body: "a" * 4001 }
    assert_response :unprocessable_entity
  end

  # @covers GUEST_COLLABORATION.sharing
  test "invalid files links count and failed storage leave no work or orphan blobs" do
    bad_inputs = [ { links: "http://example.com/file" }, { links: "javascript:alert(1)" }, { files: Array.new(11) { upload } }, {} ]
    bad_inputs.each do |input|
      assert_no_difference [ "Submission.count", "Artifact.count", "ActiveStorage::Blob.count" ] do
        post studio_project_submission_path(@studio, @project, @work), params: input
        assert_response :unprocessable_entity
      end
    end
    assert_no_difference [ "Submission.count", "Artifact.count", "ActiveStorage::Blob.count" ] do
      service = ActiveStorage::Blob.service
      begin
        service.define_singleton_method(:upload) { |*| raise IOError, "Disk failure" }
        post studio_project_submission_path(@studio, @project, @work), params: { files: [ upload ] }
      ensure
        service.singleton_class.remove_method(:upload)
      end
      assert_response :unprocessable_entity
    end
    assert_no_difference [ "Submission.count", "Artifact.count", "ActiveStorage::Blob.count" ] do
      post studio_project_submission_path(@studio, @project, @work), params: { files: [ upload ], body: "a" * 4001 }
      assert_response :unprocessable_entity
    end
    Tempfile.create([ "unsupported", ".exe" ]) do |file|
      file.write("MZ" + "\0" * 200)
      file.flush
      input = ActionDispatch::Http::UploadedFile.new(tempfile: file, filename: "tool.exe", type: "application/x-msdownload")
      assert_raises(Artifact::Invalid) { Artifact.prepare!(files: [ input ], links: nil) }
      file.truncate(Artifact::MAX_BYTES + 1)
      assert_raises(Artifact::Invalid) { Artifact.prepare!(files: [ input ], links: nil) }
    end
    assert_equal "requested", @work.reload.status
  end

  # @covers GUEST_COLLABORATION.conversations
  # @covers GUEST_COLLABORATION.access
  test "chat updates and inline sends preserve scope and validate drafts" do
    guest = enter_guest(@engagement)
    conversation = @engagement.conversation
    secret = @other.conversation.messages.create!(user: users(:one), body: "Other room secret")
    guest.post message_guest_room_path, params: { body: "Hello from Nila" }, as: :json
    assert_equal 200, guest.response.status
    assert_includes guest.response.parsed_body.fetch("html"), "Hello from Nila"
    first = conversation.messages.last
    post message_studio_project_conversation_path(@studio, @project, conversation), params: { body: "Welcome aboard" }, as: :json
    assert_response :success
    assert_includes response.parsed_body.fetch("html"), "Welcome aboard"
    guest.get messages_guest_room_path, params: { after_id: first.id }
    assert_equal 200, guest.response.status
    assert_includes guest.response.body, "Welcome aboard"
    assert_not_includes guest.response.body, "Hello from Nila"
    assert_not_includes guest.response.body, secret.body
    assert_not_includes guest.response.body, "Capture a decision"
    assert_no_difference "Message.count" do
      guest.post message_guest_room_path, params: { body: " " }, as: :json
      assert_equal 422, guest.response.status
      assert guest.response.parsed_body.fetch("error").present?
    end
    get messages_studio_project_conversation_path(@studio, @project, conversation)
    assert_response :success
    assert_includes response.body, "Hello from Nila"
    get messages_studio_project_conversation_path(@studio, @foreign_project, conversation)
    assert_response :not_found
    @engagement.close!
    guest.get messages_guest_room_path
    assert_equal 404, guest.response.status
    assert_no_difference "Message.count" do
      guest.post message_guest_room_path, params: { body: "Access revoked" }, as: :json
      assert_equal 404, guest.response.status
    end
    guest.get guest_invitation_path(token: "expired-link")
    assert_equal 404, guest.response.status
    assert_includes guest.response.body, "fresh link"
  end

  # @covers GUEST_COLLABORATION.sharing
  test "500 MB boundary accepts the limit and rejects the next byte before storage" do
    assert_equal Integer(ENV.fetch("STUDIOOS_UPLOAD_LIMIT_BYTES", 500.megabytes.to_s)), Artifact::MAX_BYTES
    Tempfile.create([ "boundary", ".txt" ]) do |file|
      file.truncate(Artifact::MAX_BYTES)
      input = ActionDispatch::Http::UploadedFile.new(tempfile: file, filename: "boundary.txt", type: "text/plain")
      service = ActiveStorage::Blob.service
      begin
        # Stop at the storage boundary so this test never reads or writes 500 MB.
        service.define_singleton_method(:upload) { |*| raise IOError, "reached storage" }
        assert_equal "reached storage", assert_raises(IOError) { Artifact.prepare!(files: [ input ], links: nil) }.message
        file.truncate(Artifact::MAX_BYTES + 1)
        assert_raises(Artifact::Invalid) { Artifact.prepare!(files: [ input ], links: nil) }
      ensure
        service.singleton_class.remove_method(:upload)
      end
    end
  end

  # @covers GUEST_COLLABORATION.assigned_tasks
  test "guest room filters assigned tasks across its projects and protects status updates" do
    second = @studio.projects.create!(title: "Second project")
    @engagement.projects << second
    outside = @studio.projects.create!(title: "Outside project")
    outside.engagements.create!(person: @person, role: "Separate room", access_until: 2.days.from_now)
    guest = enter_guest(@engagement)
    guest.get guest_room_path
    assert_includes guest.response.body, "No tasks assigned to you."

    phase = second.phases.create!(title: "Recording")
    task = second.tasks.create!(title: "Record harmony", assignee: @person, phase: phase,
      target_on: Date.tomorrow, plan_actor: users(:one), description: "Private recording notes")
    task.comments.create!(project: second, user: users(:one), body: "Internal recording comment")
    undated = @project.tasks.create!(title: "Send stems", assignee: @person)
    closed = @project.tasks.create!(title: "Previous take", assignee: @person, status: "not_doing")
    deleted = @project.tasks.create!(title: "Deleted draft", assignee: @person, deleted_at: Time.current)
    hidden = [ deleted, @project.tasks.create!(title: "Unassigned draft"),
      @project.tasks.create!(title: "Core draft", assignee: @studio.people.find_by!(user: users(:one))),
      outside.tasks.create!(title: "Outside draft", assignee: @person) ]

    guest.get guest_room_path
    section = guest.response.parsed_body.at_css("#guest-tasks")
    assert_equal [ task.title, undated.title, closed.title ], section.css("h3").map(&:text)
    assert_includes section.text, second.title
    assert_includes section.text, phase.title
    assert_equal Date.tomorrow.iso8601, section.at_css("time")["datetime"]
    [ task.description, "Internal recording comment", *hidden.map(&:title) ].each do |private_text|
      assert_not_includes guest.response.body, private_text
    end
    hidden.each do |inaccessible|
      guest.patch task_guest_room_path(task_id: inaccessible.to_param), params: { status: "done" }
      assert_equal 404, guest.response.status
    end

    path = task_guest_room_path(task_id: task.to_param)
    guest.patch path, params: { status: "in_progress" }
    assert_equal 422, guest.response.status
    version = task.lock_version
    guest.patch path, params: { status: "done", lock_version: version }
    guest.assert_redirected_to guest_room_path(anchor: "guest-tasks")
    assert_equal "done", task.reload.status
    guest.patch path, params: { status: "todo", lock_version: version }
    assert_equal 409, guest.response.status
    assert_equal "done", task.reload.status
    guest.patch path, params: { status: "todo", lock_version: task.lock_version }
    guest.assert_redirected_to guest_room_path(anchor: "guest-tasks")
    assert_equal "todo", task.reload.status
  end

  # @covers GUEST_COLLABORATION.assigned_tasks
  test "closure and expiry revoke guest task updates" do
    task = @project.tasks.create!(title: "Record", assignee: @person)
    [ @engagement, @other ].each do |engagement|
      guest = enter_guest(engagement)
      if engagement == @other
        engagement.close!
      else
        engagement.reload.update!(access_until: 1.second.ago)
      end
      guest.patch task_guest_room_path(task_id: task.to_param), params: { status: "done" }
      assert_equal 404, guest.response.status
      assert_equal "todo", task.reload.status
    end
  end

  private
    def upload
      fixture_file_upload("guest-note.txt", "text/plain")
    end

    def enter_guest(engagement)
      token = engagement.issue!
      open_session.tap do |guest|
        guest.post guest_invitation_path, params: { token: token }
        assert_equal 302, guest.response.status
      end
    end
end
