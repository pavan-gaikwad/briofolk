require "application_system_test_case"

# @covers PRIVATE_PROJECTS.create
# @covers PRIVATE_PROJECTS.access
class PrivateProjectsJourneyTest < ApplicationSystemTestCase
  test "ACCESSIBLE_UI private project creation" do
    studio = Studio.create!(name: "Fieldwork Studio")
    studio.memberships.create!(user: users(:one))
    invited = User.create!(name: "Nia Cole", email_address: "nia-private@example.test", password: "passwordpassword", password_confirmation: "passwordpassword")
    studio.memberships.create!(user: invited)
    Template.install_starters!
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    visit new_studio_project_path(studio, template_id: Template.find_by!(key: "blank", studio_id: nil).id)
    assert_field "Private project", type: "checkbox"
    assert_field "Nia Cole", type: "checkbox"
    page.execute_script(<<~JS, invited.id)
      document.getElementById("project_private").click();
      document.getElementById("member_" + arguments[0]).click();
      document.getElementById("project_title").value = "Quiet reel";
    JS
    assert_checked_field "Private project"
    assert_checked_field "Nia Cole"
    assert_field "Project name", with: "Quiet reel"
    page.execute_script("document.querySelector('form.project-creation-form').requestSubmit()")
    assert_selector "h1", text: "Quiet reel"
    assert_selector ".project-lock"
    assert_selector "button[aria-label='Add members']"
    assert_no_selector "section.project-access"
    page.execute_script("document.getElementById('project-members').showPopover()")
    assert_text "Mira Rao"
    assert_text "Nia Cole"
    page.execute_script("document.getElementById('project-members').hidePopover()")
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    %w[light dark].each do |theme|
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: theme } ])
      assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    end
  end
end
