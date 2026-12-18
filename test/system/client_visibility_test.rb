require "application_system_test_case"

# @covers STUDIO_FOUNDATION.isolation
# @covers GUEST_COLLABORATION.room
# @covers PROJECT_WORK.board
class ClientVisibilityJourneyTest < ApplicationSystemTestCase
  test "owner shares new work and a reviewer discusses it until sharing is turned off" do
    studio = Studio.create!(name: "Review studio")
    studio.memberships.create!(user: users(:one))
    project = studio.projects.create!(title: "Packaging")
    person = studio.people.create!(name: "Ari", email_address: "ari@example.test")
    client = project.engagements.create!(person: person, role: "Design reviewer", kind: "client", access_until: 1.week.from_now)
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    visit edit_studio_path(studio)
    check "Allow client-visible items"
    click_button "Save changes"

    visit studio_project_new_work_item_path(studio, project, kind: "tasks")
    fill_in "Name", with: "Approve proof"
    check "Visible to client"
    assert_field "Name", with: "Approve proof"
    assert_checked_field "Visible to client"
    click_button "Save task"
    assert_selector ".editor-task .client-visibility-badge"
    find("a[aria-label='Details for Approve proof']").click
    within("turbo-frame#task_details") do
      assert_selector ".client-visibility-badge", count: 2
      fill_in "New checklist item", with: "Check trim"
      click_button "+ Add checklist item"
      assert_field "Checklist title for Check trim"
    end
    visit new_studio_project_board_post_path(studio, project)
    fill_in "Title", with: "Cover options"
    fill_in "Body", with: "Review the attached artwork."
    attach_file "Files", Rails.root.join("public/icon.png")
    check "Visible to client"
    click_button "Publish post"
    assert_selector "header .client-visibility-badge"
    assert_selector ".client-visibility-badge + form.comment-composer"

    visit studio_project_artifacts_path(studio, project)
    attach_file "project-artifact-files", Rails.root.join("test/fixtures/files/guest-note.txt"), make_visible: true
    check "Visible to client"
    click_button "Add to project"
    assert_selector ".file-rows .client-visibility-badge"
    using_session(:client) do
      visit guest_invitation_path(token: client.issue!)
      click_on "Enter my room"
      assert_selector "#guest-shared-files", text: "guest-note.txt"
      within("#guest-shared-tasks") do
        assert_text "Checklist 0/1"
        fill_in "Your comment", with: "Trim looks right."
        click_button "Post comment"
        assert_text "Trim looks right."
      end
      within("#guest-board") { click_link "Cover options" }
      preview = window_opened_by { find_link("Preview").click }
      begin
        within_window(preview) { assert_selector "img" }
      ensure
        preview.close
      end
      fill_in "Your comment", with: "Use the first cover."
      click_button "Post comment"
      assert_selector ".comment-list .client-author-badge", text: "Client"
    end
    visit studio_project_board_post_path(studio, project, project.board_posts.sole)
    assert_selector ".comment-list li", text: /Ari.*Client.*Use the first cover/m
    visit studio_project_task_path(studio, project, project.tasks.sole)
    assert_selector ".comment-list li", text: /Ari.*Client.*Trim looks right/m
    visit edit_studio_path(studio)
    uncheck "Allow client-visible items"
    click_button "Save changes"
    using_session(:client) do
      visit guest_room_path
      assert_selector "#guest-tasks"
      assert_no_selector "#guest-board, #guest-shared-tasks, #guest-shared-files"
    end
  end
end
