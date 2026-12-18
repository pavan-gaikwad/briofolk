require "application_system_test_case"

class TaskPageTest < ApplicationSystemTestCase
  test "task page returns to the project and stays within the viewport" do
    studio = Studio.create!(name: "Fieldwork Studio")
    studio.memberships.create!(user: users(:one))
    project = studio.projects.create!(title: "Autumn campaign")
    phase = project.phases.create!(title: "Production")
    task = project.tasks.create!(title: "Gather references and agree the brief", phase: phase, description: "Collect the references before the first review.")
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector "button[aria-label='Account menu']"
    visit studio_project_task_path(studio, project, task)
    assert_selector "a.task-back", text: "Back to Autumn campaign"
    click_on "Back to Autumn campaign"
    assert_current_path studio_project_path(studio, project)
    assert_selector "h1", text: "Autumn campaign"
    [ [ 1440, "light" ], [ 390, "dark" ] ].each do |width, theme|
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: 1000, deviceScaleFactor: 1, mobile: width == 390)
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: theme } ])
      visit studio_project_task_path(studio, project, task)
      assert_field "Task name", with: task.title
      assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth"), "task page overflows at #{width}px"
      save_screenshot Rails.root.join("tmp/screenshots/task-page-#{width}-#{theme}.png")
    end
  end
end
