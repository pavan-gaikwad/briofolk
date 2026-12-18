require "application_system_test_case"

# @covers STUDIO_CLIENTS.registry
# @covers STUDIO_CLIENTS.people
# @covers STUDIO_CLIENTS.project
# @covers STUDIO_CLIENTS.privacy
# @covers STUDIO_CLIENTS.ui
class StudioClientsJourneyTest < ApplicationSystemTestCase
  test "people contacts journey" do
    studio = Studio.create!(name: "People Journey")
    studio.memberships.create!(user: users(:one))
    client = studio.clients.create!(name: "Acme")
    sign_in_through_ui
    visit studio_people_path(studio)
    click_on "Add person"
    fill_in "Name", with: "Maya"
    fill_in "person_email_address", with: "maya@example.test"
    select "Acme", from: "Current client"
    fill_in "person_phone", with: "+1 555 0100"
    assert_field "person_email_address", with: "maya@example.test"
    assert_field "person_phone", with: "+1 555 0100"
    click_button "Create person"
    assert_selector "h1", text: "Maya"
    assert_text "Acme"
    click_on "Edit person"
    assert_field "Email", readonly: true
    fill_in "Notes", with: "Core only"
    select "No client", from: "Current client"
    click_button "Save person"
    assert_text "Core only"
    assert_text "No client"
  end

  test "guest privacy and ui journey" do
    studio = Studio.create!(name: "Guest Privacy Journey")
    studio.memberships.create!(user: users(:one))
    client = studio.clients.create!(name: "Acme", notes: "Core client secret")
    person = studio.people.create!(name: "Maya", email_address: "maya@example.test", phone: "555-secret", notes: "Core person secret", client: client)
    project = studio.projects.create!(title: "Launch", client: client)
    engagement = project.engagements.create!(person: person, role: "Review", kind: "client", access_until: 1.day.from_now)
    token = engagement.issue!
    visit guest_invitation_path(token: token)
    assert_text "Reviewer — reviews work"
    click_button "Enter my room"
    assert_text "Client Acme"
    assert_text "Reviewer — reviews work"
    assert_no_text "Core client secret"
    assert_no_text "Core person secret"
    assert_no_text "555-secret"
    assert_no_link "Clients"
    assert_no_link "People"
  end

  test "accessible directories and project picker" do
    studio = Studio.create!(name: "Accessible Directory")
    studio.memberships.create!(user: users(:one))
    client = studio.clients.create!(name: "Acme")
    person = studio.people.create!(name: "Maya", email_address: "accessible@example.test", client: client)
    project = studio.projects.create!(title: "Accessible project", client: client)
    Template.install_starters!
    blank = Template.find_by!(key: "blank", studio_id: nil)
    sign_in_through_ui
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)

    paths = [
      studio_clients_path(studio), new_studio_client_path(studio), edit_studio_client_path(studio, client),
      studio_people_path(studio), new_studio_person_path(studio), edit_studio_person_path(studio, person),
      new_studio_project_path(studio, template_id: blank.id), edit_studio_project_path(studio, project),
      new_studio_project_engagement_path(studio, project)
    ]
    %w[light dark].each do |theme|
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: theme } ])
      paths.each do |path|
        visit path
        assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth"), "horizontal overflow at #{path} in #{theme} mode"
        page.all("input:not([type=hidden]), select, textarea").each do |field|
          if field[:id].present?
            labelled = page.has_css?("label[for='#{field[:id]}']", visible: :all) || field.has_xpath?("ancestor::label") || field[:"aria-label"].present? || field[:"aria-labelledby"].present?
            assert labelled, "unlabelled field #{field[:id]} at #{path} in #{theme} mode"
          end
        end
        page.execute_script("document.activeElement.blur()")
        page.find("body").send_keys(:tab)
        assert_not_equal "BODY", page.evaluate_script("document.activeElement.tagName"), "no keyboard focus at #{path} in #{theme} mode"
      end
    end
  end

  test "project clients journey" do
    studio = Studio.create!(name: "Project Client Journey")
    studio.memberships.create!(user: users(:one))
    studio.clients.create!(name: "Acme")
    Template.install_starters!
    blank = Template.find_by!(key: "blank", studio_id: nil)
    sign_in_through_ui
    visit new_studio_project_path(studio, template_id: blank.id)
    fill_in "Project name", with: "Launch"
    select "Acme", from: "Client"
    click_button "Create project"
    assert_selector "h1", text: "Launch"
    assert_text "Client Acme"
    find(".project-options summary").click unless has_selector?(".project-options[open]", wait: 0)
    click_on "Edit project"
    select "No client", from: "Client"
    click_button "Save project"
    assert_no_text "Client Acme"
  end

  test "clients registry journey" do
    studio = Studio.create!(name: "Open Window")
    studio.memberships.create!(user: users(:one))
    sign_in_through_ui

    visit studio_clients_path(studio)
    assert_selector "h1", text: "Clients"
    assert_text "Clients are optional."
    click_on "Add client"
    fill_in "Client name", with: "Starbucks"
    fill_in "Client notes", with: "Launch partner"
    click_button "Create client"
    assert_selector "h1", text: "Starbucks"
    assert_text "Launch partner"

    click_on "Edit client"
    fill_in "Client name", with: "Starbucks Coffee"
    click_button "Save client"
    assert_selector "h1", text: "Starbucks Coffee"
    click_button "Archive client"
    assert_selector "h1", text: "Clients"
    click_on "Archived"
    click_on "Starbucks Coffee"
    click_button "Restore client"
    assert_selector "h1", text: "Starbucks Coffee"
    assert_no_text "Archived client"
  end

  private
    def sign_in_through_ui
      visit new_session_path
      fill_in "Email address", with: users(:one).email_address
      fill_in "Password", with: "password"
      click_button "Sign in"
      assert_selector "button[aria-label='Account menu']"
    end
end
