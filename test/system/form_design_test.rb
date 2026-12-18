require "application_system_test_case"

class FormDesignTest < ApplicationSystemTestCase
  test "creation and editing forms fit desktop and phone screens" do
    studio = Studio.create!(name: "Fieldwork Studio")
    studio.memberships.create!(user: users(:one))
    project = studio.projects.create!(title: "Autumn campaign")
    client = studio.clients.create!(name: "North House")
    person = studio.people.create!(name: "Asha Menon", email_address: "asha@example.test")
    engagement = project.engagements.create!(person: person, role: "Creative direction", access_until: 1.month.from_now)
    entry = project.money_entries.create!(title: "Production fee", committed_amount: 10000, actor: users(:one))
    phase = project.phases.create!(title: "Production")
    template = studio.templates.create!(name: "Campaign", key: "campaign", category: "Design", structure: Template::LISTS.to_h { |key| [ key, [] ] })
    public_paths = [ new_registration_path, new_session_path, new_password_path, edit_password_path(token: users(:one).password_reset_token), new_guest_return_path ]
    [ [ 1440, "light" ], [ 390, "dark" ] ].each do |width, theme|
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: 1000, deviceScaleFactor: 1, mobile: width == 390)
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: theme } ])
      public_paths.each do |path|
        visit path
        assert_selector ".form-page"
        assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
      end
      save_screenshot Rails.root.join("tmp/screenshots/account-form-#{width}.png")
    end
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector "h1", text: studio.name
    paths = [ new_studio_path, edit_studio_path(studio), new_studio_client_path(studio), edit_studio_client_path(studio, client),
      new_studio_person_path(studio), edit_studio_person_path(studio, person), new_studio_template_path(studio), edit_studio_template_path(studio, template),
      new_studio_project_path(studio), new_studio_project_path(studio, template_id: template.id), edit_studio_project_path(studio, project),
      new_studio_project_money_entry_path(studio, project), edit_studio_project_money_entry_path(studio, project, entry),
      new_studio_project_engagement_path(studio, project), edit_studio_project_engagement_path(studio, project, engagement),
      new_studio_project_decision_path(studio, project), studio_project_new_work_item_path(studio, project, kind: "phases"),
      studio_project_edit_work_item_path(studio, project, kind: "phases", id: phase.id) ]
    [ [ 1440, "light" ], [ 390, "dark" ] ].each do |width, theme|
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: 1000, deviceScaleFactor: 1, mobile: width == 390)
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: theme } ])
      paths.each_with_index do |path, index|
        visit path
        assert_selector ".form-page"
        assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth"), "#{path} overflows at #{width}px"
        save_screenshot Rails.root.join("tmp/screenshots/form-#{index}-#{width}.png") if [ 1, 3, 9, 12, 14, 18 ].include?(index)
      end
    end
  ensure
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [])
  end
end
