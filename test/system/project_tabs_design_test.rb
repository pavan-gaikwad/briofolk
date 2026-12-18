require "application_system_test_case"

class ProjectTabsDesignTest < ApplicationSystemTestCase
  test "project tabs stay readable at desktop and phone widths" do
    studio = Studio.create!(name: "Fieldwork Studio")
    studio.memberships.create!(user: users(:one))
    project = studio.projects.create!(title: "Autumn campaign")
    person = studio.people.create!(name: "Asha Menon", email_address: "asha@example.test")
    project.engagements.create!(person: person, role: "Creative direction and production", access_until: 1.month.from_now)
    project.artifacts.create!(url: "https://example.com/campaign/creative-direction-and-production-notes")
    project.decisions.create!(statement: "Launch the campaign after the final creative review.", user: users(:one))
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector "h1", text: studio.name
    paths = {
      people: studio_project_engagements_path(studio, project),
      decisions: studio_project_decisions_path(studio, project),
      files: studio_project_artifacts_path(studio, project)
    }
    [ [ 1440, "light" ], [ 390, "dark" ] ].each do |width, theme|
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: 1000, deviceScaleFactor: 1, mobile: width == 390)
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: theme } ])
      paths.each do |name, path|
        visit path
        assert_selector ".project-surface .project-tabs a[aria-current='page']", count: 1
        assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth"), "#{name} overflows at #{width}px"
        save_screenshot Rails.root.join("tmp/screenshots/project-tab-#{name}-#{width}.png")
      end
    end
  ensure
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [])
  end
end
