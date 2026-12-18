require "application_system_test_case"

# @covers PROJECT_WORK.board
class BoardPostsJourneyTest < ApplicationSystemTestCase
  test "publish preview and discuss a post through to deletion on a dark mobile screen" do
    studio = Studio.create!(name: "Studio")
    studio.memberships.create!(user: users(:one))
    project = studio.projects.create!(title: "Launch")
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "dark" } ])
    visit studio_project_path(studio, project)
    within(".project-tabs") { click_link "Message board" }
    click_link "New post"
    fill_in "Title", with: "Which cover?"
    select "Question", from: "Category"
    fill_in "Body", with: "Compare the artwork."
    attach_file "Files", Rails.root.join("public/icon.png")
    assert_no_overflow
    click_button "Publish post"
    assert_selector "h2", text: "Which cover?"
    assert_text "Question"
    preview = window_opened_by { find_link("Preview", exact: true).click }
    begin
      within_window(preview) do
        assert_current_path artifact_path(project.board_posts.sole.artifacts.sole, disposition: "inline")
        assert_selector "img"
      end
    ensure
      preview.close
    end
    click_button "Pin post"
    assert_text "Pinned"
    fill_in "Your comment", with: "Use the first."
    click_button "Post comment"
    assert_selector ".comment-list", text: "Use the first."
    assert_no_overflow
    click_link "Edit post"
    fill_in "Title", with: "Cover chosen"
    click_button "Save changes"
    click_link "← Message board"
    assert_selector ".board-row", text: "1 comment · 1 attachment"
    assert_no_overflow
    click_link "Cover chosen"
    accept_confirm { find_button("Delete post").click }
    assert_text "No posts yet"
    assert_empty project.board_posts
  ensure
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [])
  end

  private
    def assert_no_overflow
      assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    end
end
