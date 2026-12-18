require "application_system_test_case"

class DecisionsAndMentionsTest < ApplicationSystemTestCase
  test "manage decisions and open a high attention mention" do
    studio = Studio.create!(name: "Window Studio")
    studio.memberships.create!(user: users(:one))
    studio.memberships.create!(user: users(:two))
    project = studio.projects.create!(title: "River")
    person = studio.people.find_by!(user: users(:one))
    chat = Conversation.group_for(project)
    message = chat.messages.create!(user: users(:two), body: "@#{person.studio_name} please confirm the launch plan", mention_ids: [ person.id ])
    visit new_session_path
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    page.current_window.resize_to(1440, 1000)
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "light" } ])
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector "button[aria-label='Account menu']"
    visit studio_project_decisions_path(studio, project)
    click_on "Add decision"
    fill_in "Decision", with: "Release the acoustic version first"
    click_on "Add decision"
    assert_selector ".decision-statement", text: "Release the acoustic version first"
    find("summary", text: "Edit decision", exact_text: true).click
    fill_in "update-statement", with: "Release the acoustic version in November"
    fill_in "update-reason", with: "Allow time for the final mix"
    click_on "Edit decision"
    assert_selector ".decision-statement", text: "in November"
    assert_selector ".decision-history", text: "Allow time for the final mix"
    fill_in "Your comment", with: "The artist has confirmed the date."
    click_on "Post comment"
    assert_selector ".comment-list", text: "artist has confirmed"
    save_screenshot Rails.root.join("tmp/screenshots/decision-desktop.png")
    find("summary", text: "Archive decision", exact_text: true).click
    fill_in "archive-reason", with: "The release is on hold"
    click_on "Archive decision"
    assert_selector ".decision-statement .money-status", text: "Archived"
    find("summary", text: "Restore decision", exact_text: true).click
    fill_in "restore-reason", with: "The release has resumed"
    click_on "Restore decision"
    assert_selector ".decision-statement .money-status", text: "Active"
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "dark" } ])
    assert page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")
    save_screenshot Rails.root.join("tmp/screenshots/decision-dark-mobile.png")
    visit mentions_studio_notifications_path(studio)
    assert_selector "h1", text: "Mentions"
    assert_selector ".mention-excerpt", text: "please confirm"
    save_screenshot Rails.root.join("tmp/screenshots/mentions-dark-mobile.png")
    click_on "Open mention"
    assert_selector "#message-#{message.id}:target", text: "please confirm"
    assert_selector "a[aria-label='Mentions (0)']"
  end
end
