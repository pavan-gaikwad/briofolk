require "application_system_test_case"

# @covers STUDIO_NOW.dependencies
# @covers STUDIO_NOW.impact
# @covers STUDIO_NOW.calendar
class StudioNowJourneyTest < ApplicationSystemTestCase
  test "studio projects and latest five activities expand inline" do
    studio = Studio.create!(name: "Fieldwork Studio")
    studio.memberships.create!(user: users(:one))
    projects = [ "Autumn campaign", "Community website", "Independent portfolio" ].map do |title|
      studio.projects.create!(title: title, mission: "Make thoughtful work with a clear story and a considered finish.")
    end
    3.times { |i| projects.last.phases.create!(title: "Stage #{i}", target_on: studio.today + i, plan_actor: users(:one)) }
    projects.first.deliverables.create!(title: "Creative direction", target_on: studio.today - 1, plan_actor: users(:one))
    person = studio.people.create!(name: "Asha Menon", email_address: "asha@example.test")
    projects.first.engagements.create!(person: person, role: "Design direction", agreed_amount: 25000, money_actor: users(:one), access_until: 1.month.from_now)
    visit new_session_path
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    page.current_window.resize_to(1440, 1000)
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "light" } ])
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector "h1", text: studio.name
    assert_selector ".studio-home .studio-bento > section", count: 3
    assert_selector ".project-card", count: 3
    assert_selector ".activity-card", count: 5
    save_screenshot Rails.root.join("tmp/screenshots/studio-home-cards-desktop.png")
    find(".activity-more summary").click
    assert_selector ".activity-card", count: StudioActivity.for(studio).size
    assert_text "Show less activity"
    find(".activity-more summary").click
    assert_selector ".activity-card", count: 5
    fill_in "Filter activity", with: "Community website"
    click_button "Filter"
    assert_selector ".activity-card", count: 1
    within(".activity-card") { assert_link "Community website" }
    fill_in "Filter activity", with: ""
    click_button "Filter"
    assert_selector ".activity-card", count: 5
    find(".project-card a[aria-label='Autumn campaign']").click
    assert_selector "h1", text: "Autumn campaign"
    visit studio_path(studio)
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    within(".mobile-tabbar") { click_link "Inbox" }
    within(".inbox-subtabs") { click_link "Activity" }
    %w[light dark].each do |theme|
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: theme } ])
      assert_selector ".activity-card", count: StudioActivity.for(studio).size
      assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
      save_screenshot Rails.root.join("tmp/screenshots/studio-home-cards-#{theme}-mobile.png")
    end
  end

  test "connect work record human impact and resolve a studio blocker" do
    studio = Studio.create!(name: "Studio Now")
    studio.memberships.create!(user: users(:one))
    project = studio.projects.create!(title: "Monsoon")
    project.deliverables.create!(title: "Final mix", target_on: Date.current - 1, plan_actor: users(:one))
    master = project.phases.create!(title: "Mastering")
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_text "Latest activity"
    visit studio_project_edit_work_item_path(studio, project, kind: "phases", id: master.id)
    select "Monsoon · Deliverable · Final mix", from: "Waits on"
    fill_in "Dependency explanation (optional)", with: "Needs approved mix"
    click_on "Add dependency"
    assert_text "Dependency added."
    fill_in "Impact note", with: "Check the mastering session with the engineer."
    click_on "Record impact note"
    assert_text "Impact note recorded."
    assert_selector ".history-list", text: "Check the mastering session with the engineer."
    click_on "Remove dependency"
    assert_text "Dependency removed. History retained."
    select "Monsoon · Deliverable · Final mix", from: "Waits on"
    click_on "Add dependency"
    assert_text "Dependency added."
    visit studio_path(studio)
    within ".studio-activity" do
      assert_text "Impact note: Check the mastering session with the engineer."
    end
    save_screenshot Rails.root.join("tmp/screenshots/studio-now-desktop.png")
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    save_screenshot Rails.root.join("tmp/screenshots/studio-now-mobile.png")
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "dark" } ])
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    save_screenshot Rails.root.join("tmp/screenshots/studio-now-dark-mobile.png")
  end
end
