require "application_system_test_case"

class MobileViewportTest < ApplicationSystemTestCase
  test "mobile pages fit the screen and controls avoid focus zoom" do
    studio = Studio.create!(name: "Small Hours")
    studio.memberships.create!(user: users(:one))
    project = studio.projects.create!(title: "A short film")
    phase = project.phases.create!(title: "Production")
    project.tasks.create!(title: "Storyboard", phase: phase)

    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    visit new_session_path
    assert_mobile_fit
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector "button[aria-label='Account menu']", visible: :all

    [ 390, 320 ].each do |width|
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: 844, deviceScaleFactor: 1, mobile: true)
      visit studios_path
      assert_mobile_fit
      visit studio_project_path(studio, project)
      assert_mobile_fit
      visit edit_studio_project_path(studio, project)
      assert_selector "input[autofocus]"
      assert_mobile_fit
      visit work_studio_project_path(studio, project)
      assert_field "Task name", with: "Storyboard"
      assert_mobile_fit
    end
    save_screenshot Rails.root.join("tmp/screenshots/work-mobile-320.png")
  ensure
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end

  private

  def assert_mobile_fit
    assert page.evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth"), "Page overflows the mobile viewport"
    assert_in_delta 1, page.evaluate_script("visualViewport.scale"), 0.01
    controls = all("input:not([type=hidden]):not([type=checkbox]):not([type=radio]), select, textarea")
    controls.each do |control|
      assert_operator page.evaluate_script("parseFloat(getComputedStyle(arguments[0]).fontSize)", control), :>=, 16
    end
  end
end
