require "application_system_test_case"

# @covers GUEST_COLLABORATION.engagements
# @covers GUEST_COLLABORATION.access
# @covers GUEST_COLLABORATION.sharing
# @covers GUEST_COLLABORATION.review
# @covers GUEST_COLLABORATION.conversations
# @covers GUEST_COLLABORATION.room
class GuestJourneyTest < ApplicationSystemTestCase
  test "invite a collaborator revise approve and close the room" do
    studio = Studio.create!(name: "Open Window")
    studio.memberships.create!(user: users(:one))
    project = studio.projects.create!(title: "River", mission: "Private core strategy")
    work = project.deliverables.create!(title: "Vocal take")
    visit new_session_path
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    page.current_window.resize_to(1440, 1000)
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "light" } ])
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector "button[aria-label='Account menu']"
    visit studio_project_path(studio, project)
    within(".project-tabs") { find(".project-tabs-more summary").click; click_on "People", exact: true }
    find_link("New engagement").send_keys(:enter)
    assert_current_path new_studio_project_engagement_path(studio, project)
    save_screenshot Rails.root.join("tmp/screenshots/forms-engagement.png")
    fill_in "Name", with: "Nila Shah"
    fill_in "Email address", with: "nila@example.test"
    fill_in "Role / engagement name", with: "Guest vocals"
    fill_in "Guest brief", with: "A warm, intimate vocal. Leave room at the end."
    wait_for_turbo
    find("summary", text: "Agreement terms").scroll_to(:center).click
    fill_in "Terms", with: "Two takes and one revision."
    fill_in "Agreed amount", with: "2500"
    click_button "Save engagement"
    assert_selector "h1", text: "Guest vocals"
    check "Vocal take"
    click_on "Save shared work"
    assert_text "Shared work updated."
    within("section", text: "Selected references") do
      attach_file "Files", Rails.root.join("test/fixtures/files/guest-note.txt")
      click_on "Share reference"
    end
    assert_text "Reference shared."
    click_on "Invite guest"
    assert_text "Invitation prepared."
    invitation = URI.parse(ActionMailer::Base.deliveries.last.body.decoded[/https?:\/\/\S+/]).request_uri
    engagement = project.engagements.last
    using_session(:guest) do
      visit invitation
      save_screenshot Rails.root.join("tmp/screenshots/guest-invitation.png")
      click_on "Enter my room"
      assert_selector "h1", text: "Guest vocals"
      assert_no_text "Private core strategy"
      assert_no_link "People", exact: true
      assert_text "2,500.00"
      assert_text "guest-note.txt"
      assert_no_overflow
      save_screenshot Rails.root.join("tmp/screenshots/guest-room-desktop.png")
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
      assert_no_overflow
      save_screenshot Rails.root.join("tmp/screenshots/guest-room-mobile.png")
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "dark" } ])
      assert_no_overflow
      save_screenshot Rails.root.join("tmp/screenshots/guest-room-dark-mobile.png")
      within("#deliverable_#{work.id}") do
        find("summary", text: "Submit work").click
        fill_in "Submission note", with: "First take."
        attach_file "Files", Rails.root.join("test/fixtures/files/guest-note.txt")
        click_on "Submit for review"
      end
      assert_text "Work submitted for review."
      assert_text "Version 1"
      fill_in "Message", with: "Would you like a quieter ending?"
      find_button("Send message").scroll_to(:center).click
      assert_text "Would you like a quieter ending?"
      assert_field "Message", with: ""
    end
    visit studio_project_submission_path(studio, project, work)
    fill_in "Review feedback", with: "Yes, soften the last line."
    click_on "Request changes"
    assert_text "Review recorded."
    using_session(:guest) do
      visit guest_room_path
      assert_text "Yes, soften the last line."
      within("#deliverable_#{work.id}") do
        find("summary", text: "Submit work").click
        fill_in "HTTPS links", with: "https://example.com/vocal-revision.wav"
        click_on "Submit for review"
      end
      assert_text "Version 2"
    end
    visit studio_project_submission_path(studio, project, work)
    click_on "Approve"
    assert_text "Review recorded."
    assert_equal "approved", work.reload.status
    visit studio_project_decisions_path(studio, project)
    assert_text "Approved: Vocal take"
    visit studio_project_conversations_path(studio, project)
    find("summary", text: "Private conversations", exact_text: true).click
    click_on "Guest vocals", exact: true
    find("summary", text: "Capture a decision").click
    fill_in "Decision statement", with: "Keep the quiet ending."
    click_on "Save decision"
    fill_in "Search decisions", with: "quiet ending"
    click_on "Filter"
    assert_text "Keep the quiet ending."
    visit studio_project_engagement_path(studio, project, engagement)
    accept_confirm { click_on "Close guest access" }
    assert_text "Guest access closed."
    using_session(:guest) do
      visit guest_room_path
      assert_text "This page isn't available."
    end
    visit studio_project_submission_path(studio, project, work)
    assert_text "Version 2"
  end

  test "guest chat sends inline and receives replies without losing a draft" do
    studio = Studio.create!(name: "Open Window")
    project = studio.projects.create!(title: "River")
    person = studio.people.create!(name: "Nila Shah", email_address: "nila@example.test")
    engagement = project.engagements.create!(person: person, role: "Guest vocals", brief: "A warm, intimate vocal. Leave room at the end.", access_until: 1.day.from_now)
    conversation = engagement.conversation
    conversation.messages.create!(user: users(:one), body: "Welcome, Nila! The brief is here whenever you need it.")
    visit guest_invitation_path(token: engagement.issue!)
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    page.current_window.resize_to(1440, 1000)
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "light" } ])
    save_screenshot Rails.root.join("tmp/screenshots/guest-invitation.png")
    click_on "Enter my room"
    assert_selector ".chat-message", text: "Welcome, Nila!"
    fill_in "Message", with: "Thanks, lovely to be here!", fill_options: { rapid: true }
    assert_field "Message", with: "Thanks, lovely to be here!"
    find_button("Send message").scroll_to(:center).click
    assert_selector ".chat-message-own", text: "Thanks, lovely to be here!"
    assert_field "Message", with: ""
    fill_in "Message", with: "A draft while I wait", fill_options: { rapid: true }
    conversation.messages.create!(user: users(:one), body: "Looking forward to your first take.")
    assert_text "Looking forward to your first take.", wait: 10
    assert_field "Message", with: "A draft while I wait"
    assert_no_overflow
    save_screenshot Rails.root.join("tmp/screenshots/guest-chat-desktop.png")
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    assert_no_overflow
    save_screenshot Rails.root.join("tmp/screenshots/guest-chat-mobile.png")
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "dark" } ])
    save_screenshot Rails.root.join("tmp/screenshots/guest-chat-dark-mobile.png")
    find(".chat-composer summary").scroll_to(:center).click
    fill_in "HTTPS links", with: "http://example.com/reference", fill_options: { rapid: true }
    attach_file "Files", Rails.root.join("test/fixtures/files/guest-note.txt")
    find_button("Send message").scroll_to(:center).click
    assert_selector ".chat-status", text: /HTTPS/
    assert_field "Message", with: "A draft while I wait"
    assert_equal 1, page.evaluate_script(%q(document.querySelector('input[type="file"]').files.length))
    fill_in "HTTPS links", with: ""
    find_button("Send message").scroll_to(:center).click
    assert_selector ".chat-message-own", text: "guest-note.txt"
    assert_field "Message", with: ""
    engagement.close!
    assert_selector ".chat-status", text: "Access has ended", wait: 10
    assert_button "Send message", disabled: true
  end

  test "client sees shared work and approves the core submission" do
    studio = Studio.create!(name: "Client studio")
    project = studio.projects.create!(title: "Film")
    person = studio.people.create!(name: "Asha", email_address: "asha@example.test")
    engagement = project.engagements.create!(person: person, kind: "client", role: "Cut approval", access_until: 1.day.from_now)
    work = project.deliverables.create!(title: "First cut")
    engagement.deliverables << work
    artifacts = Artifact.prepare!(files: [], links: "https://example.com/cut.mp4")
    work.submit!({ user: users(:one) }, artifacts: artifacts)
    visit guest_invitation_path(token: engagement.issue!)
    click_on "Enter my room"
    assert_text "First cut"
    assert_no_text "Submit work"
    click_on "Approve"
    assert_text "Review recorded."
    assert_equal "approved", work.reload.status
  end

  # @covers GUEST_COLLABORATION.assigned_tasks
  test "guest follows an assignment alert and completes and reopens the task" do
    studio = Studio.create!(name: "Recording studio")
    project = studio.projects.create!(title: "Album")
    person = studio.people.create!(name: "Singer", email_address: "singer@example.test")
    engagement = project.engagements.create!(person: person, role: "Vocals", access_until: 1.day.from_now)
    visit guest_invitation_path(token: engagement.issue!)
    click_on "Enter my room"
    assert_text "No tasks assigned to you."
    task = project.tasks.create!(title: "Record harmony", assignee: person)
    visit notifications_guest_room_path
    assert_text "Task assigned to you"
    click_on "Open update"
    within "#guest-tasks" do
      assert_text task.title
      click_on "Mark done"
      assert_button "Reopen"
      click_on "Reopen"
      assert_button "Mark done"
    end
    assert_equal "todo", task.reload.status
  end

  private
    def assert_no_overflow
      assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    end
end
