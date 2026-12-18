require "application_system_test_case"

class ProjectChatBrowserTest < ApplicationSystemTestCase
  test "project chat mentions sends and receives without losing drafts" do
    studio = Studio.create!(name: "Window Studio")
    studio.memberships.create!(user: users(:one))
    project = studio.projects.create!(title: "River")
    person = studio.people.create!(name: "Nila Shah", email_address: "nila@example.test")
    guest = project.engagements.create!(person: person, role: "Vocals", access_until: 1.day.from_now, accepted_at: Time.current)
    chat = Conversation.group_for(project)
    chat.messages.create!(engagement: guest, body: "The new vocal take is ready. Can we review it together?")
    visit new_session_path
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    page.current_window.resize_to(1440, 1000)
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "light" } ])
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector "button[aria-label='Account menu']"
    visit studio_project_conversations_path(studio, project)
    find("#chat_body").scroll_to(:center)
    find("#chat_body").click
    page.driver.browser.execute_cdp("Input.insertText", text: "Thanks @Ni")
    assert_selector ".mention-picker button", text: "Nila Shah"
    find("#chat_body").send_keys(:arrow_down)
    assert_equal "Nila Shah", page.evaluate_script("document.activeElement.textContent")
    find(".mention-picker button", text: "Nila Shah").click
    assert_field "Message", with: "Thanks @Nila Shah "
    find_button("Send message").scroll_to(:center).click
    assert_selector ".chat-message-own .chat-mention", text: "@Nila Shah"
    assert_field "Message", with: ""
    find(".chat-mention-button").click
    find(".mention-picker button[data-person-id='all']").click
    assert_field "Message", with: "@all "
    find_button("Send message").scroll_to(:center).click
    assert_selector ".chat-message-own .chat-mention", text: "@all", exact_text: true
    assert Notification.where(source: chat.messages.order(:id).last, engagement: guest, mention: true).exists?
    find("#chat_body").scroll_to(:center)
    find("#chat_body").click
    page.driver.browser.execute_cdp("Input.insertText", text: "Draft for later")
    assert_field "Message", with: "Draft for later"
    chat.messages.create!(engagement: guest, body: "I will upload the stems this afternoon.")
    assert_selector ".chat-message", text: "upload the stems", wait: 10
    assert_field "Message", with: "Draft for later"
    save_screenshot Rails.root.join("tmp/screenshots/project-chat-desktop.png")
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    %w[light dark].each do |theme|
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: theme } ])
      assert page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")
      save_screenshot Rails.root.join("tmp/screenshots/project-chat-#{theme}-mobile.png")
    end
  end
end
