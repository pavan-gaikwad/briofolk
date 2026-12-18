require "application_system_test_case"

class CommentsBrowserTest < ApplicationSystemTestCase
  test "comment on tasks files and links and follow project activity" do
    studio = Studio.create!(name: "Fieldwork")
    studio.memberships.create!(user: users(:one))
    project = studio.projects.create!(title: "Autumn campaign")
    task = project.tasks.create!(title: "Review the creative direction")
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "light" } ])
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector "button[aria-label='Account menu']"
    visit work_studio_project_path(studio, project)
    comment_link = find("button[aria-label='Comments on #{task.title} (0)']")
    page.execute_script("arguments[0].click()", comment_link)
    assert_selector ".task-comments-popover:popover-open"
    assert_no_selector "dialog[open]"
    within ".task-comments-popover" do
      fill_in "Your comment", with: "Let's keep the warmer palette for the first direction."
      page.execute_script("arguments[0].form.requestSubmit()", find_field("Your comment"))
      assert_selector ".comment-body", text: "warmer palette"
    end
    visit studio_project_path(studio, project)
    within ".project-activity" do
      assert_text "warmer palette"
      activity = find_link("Comment on #{task.title}")
      page.execute_script("arguments[0].click()", activity)
    end
    assert_selector ".comment-body", text: "warmer palette"
    visit studio_project_artifacts_path(studio, project)
    within ".inline-file-composer" do
      fill_in "HTTPS links", with: "https://example.com/creative-direction"
      assert_field "HTTPS links", with: "https://example.com/creative-direction"
      attach_file "Files", Rails.root.join("test/fixtures/files/guest-note.txt"), make_visible: true
      click_button "Add to project"
    end
    assert_selector ".file-rows > li", count: 2
    [ "guest-note.txt", "https://example.com/creative-direction" ].each do |label|
      find("a[aria-label='Comments on #{label} (0)']").click
      fill_in "Your comment", with: "Ready for your review: #{label}"
      click_on "Post comment"
      assert_selector ".comment-body", text: "Ready for your review"
      visit studio_project_artifacts_path(studio, project)
      assert_selector "a[aria-label='Comments on #{label} (1)']"
    end
    save_screenshot Rails.root.join("tmp/screenshots/files-comments-desktop.png")
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    assert page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")
    save_screenshot Rails.root.join("tmp/screenshots/files-comments-mobile.png")
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "dark" } ])
    save_screenshot Rails.root.join("tmp/screenshots/files-comments-dark.png")
    find("a[aria-label='Comments on guest-note.txt (1)']").click
    assert_selector ".comment-body", text: "Ready for your review"
    assert page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")
    save_screenshot Rails.root.join("tmp/screenshots/comment-thread-mobile.png")
    visit studio_project_path(studio, project)
    assert_selector ".project-activity .activity-excerpt", text: "Ready for your review"
  ensure
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [])
  end
end
