require "application_system_test_case"

# @covers REPEAT_COLLABORATION.team
# @covers REPEAT_COLLABORATION.return
# @covers REPEAT_COLLABORATION.notifications
class RepeatCollaborationJourneyTest < ApplicationSystemTestCase
  test "owner manages team and returning guest reads notifications on a phone" do
    studio = Studio.create!(name: "Repeat studio")
    studio.memberships.create!(user: users(:one))
    member = studio.memberships.create!(user: users(:two))
    project = studio.projects.create!(title: "Release")
    person = studio.people.create!(name: "Riya", email_address: "riya@example.test")
    guest = project.engagements.create!(person: person, role: "Vocal take", access_until: 2.days.from_now)
    guest.accept!(guest.issue!)
    guest.conversation.messages.create!(user: users(:one), body: "Ready when you are")
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "light" } ])
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector "button[aria-label='Account menu']"
    click_on "Account menu"
    assert_selector "#account-menu:popover-open", text: users(:one).email_address
    assert_link "Switch studio"
    page.find("body").send_keys(:escape)
    assert_no_selector "#account-menu:popover-open"
    visit edit_studio_path(studio)
    assert_selector "h2", text: "Team", exact_text: true
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    assert_no_overflow
    find("#team").scroll_to(:center)
    save_screenshot Rails.root.join("tmp/screenshots/repeat-team-mobile.png")
    accept_confirm do
      click_on "Transfer ownership to #{member.name}"
    end
    assert_text "Studio ownership updated."
    assert_button "Leave studio"
    assert_no_button "Remove #{member.name}"
    visit new_guest_return_path
    assert_selector "h1", text: "Return to your guest room"
    find_field("Email address").click
    fill_in "Email address", with: person.email_address, fill_options: { clear: :backspace }
    assert_field "Email address", with: person.email_address
    click_button "Email my room links"
    assert_text "If this email has an active guest room"
    body = ActionMailer::Base.deliveries.last.body.to_s
    token = body.match(/token=([^\s]+)/)[1]
    visit guest_return_path(token: token)
    click_button "Enter room"
    assert_text "Ready when you are"
    assert_selector ".notifications-link svg use[href$='#bell-bold']"
    assert_selector ".notification-badge", text: "1"
    find("a[aria-label='Notifications (1)']").click
    assert_selector "h1", text: "Notifications"
    assert_text "1 unread"
    assert_text "Release · Vocal take"
    assert_no_overflow
    save_screenshot Rails.root.join("tmp/screenshots/repeat-notifications-mobile.png")
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "dark" } ])
    uncheck "Email me about new work updates"
    click_button "Save email preference"
    assert_text "Email preference saved."
    assert_not guest.reload.email_notifications?
    assert_no_overflow
    save_screenshot Rails.root.join("tmp/screenshots/repeat-notifications-dark.png")
    click_button "Open update"
    assert_text "Ready when you are"
    assert_selector "a[aria-label='Notifications (0)']"
    assert_no_selector ".notification-badge"
    click_button "Leave room"
    assert_selector "h1", text: "Return to your guest room"
  end

  private
    def assert_no_overflow
      assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    end
end
