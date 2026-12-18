require "application_system_test_case"

# @covers REUSABLE_WORK.library
# @covers REUSABLE_WORK.nesting
# @covers REUSABLE_WORK.context
# @covers REUSABLE_WORK.starters
class ReusableWorkJourneyTest < ApplicationSystemTestCase
  test "create an EP customize a child and capture reusable structure" do
    Template.install_starters!
    studio = Studio.create!(name: "Repeat Studio")
    studio.memberships.create!(user: users(:one))
    visit new_session_path
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    page.current_window.resize_to(1440, 1000)
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "light" } ])
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    find(".sidebar-admin summary").click unless has_selector?(".sidebar-admin[open]", wait: 0)
      click_on "Studio settings"
    click_on "Templates", exact: true
    assert_text "Short Film"
    assert_text "Indie App"
    save_screenshot Rails.root.join("tmp/screenshots/templates-desktop.png")
    click_on "Use Album/EP"
    wait_for_turbo
    find("summary", text: "Structure").click
    assert_text "Release package"
    fill_in "Project name", with: "Monsoon EP"
    choose "Yes, add sub-projects"
    select "2", from: "Count 1"
    assert_equal "2", find_field("Count 1").value
    assert_field "Project name", with: "Monsoon EP"
    assert_equal [], page.evaluate_script("Array.from(document.querySelectorAll('input,select,textarea')).filter(e => !e.checkValidity()).map(e => [e.name, e.validationMessage])")
    click_on "Create project"
    assert_selector "h1", text: "Monsoon EP"
    studio.projects.create!(title: "Paper Boats", mission: "A short film about the places we leave behind.", status: "active")
    studio.projects.create!(title: "Field Notes", mission: "A small app for collecting ideas on the move.", status: "active")
    visit studio_path(studio)
    assert_selector ".project-card", count: 3
    save_screenshot Rails.root.join("tmp/screenshots/project-cards-desktop.png")
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "dark" } ])
    within(".mobile-tabbar") { click_link "Projects" }
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    save_screenshot Rails.root.join("tmp/screenshots/project-cards-dark-mobile.png")
    within(".project-directory-list") { find("a[aria-label='Song 1']").click }
    wait_for_turbo
    assert_selector ".breadcrumbs", text: "Monsoon EP"
    find(".project-options summary").click unless has_selector?(".project-options[open]", wait: 0)
    click_on "Edit project"
    wait_for_turbo
    find("details:not([open]) > summary", text: "Project setup").click if page.has_selector?("details:not([open]) > summary", text: "Project setup", wait: 0)
    fill_in "Tags", with: "Acoustic, EP"
    find("summary", text: "Project details").click
    fill_in "Format", with: "Stereo master"
    click_on "Save project"
    assert_selector "h1", text: "Song 1"
    assert_equal "Stereo master", studio.projects.find_by!(title: "Song 1").context.dig("values", "Format")
    within(".project-tabs") { click_on "Tasks", exact: true }
    find(".work-secondary > summary", text: "Structure & milestones", exact_text: true).click
    find(".project-options summary").click unless has_selector?(".project-options[open]", wait: 0)
    click_on "Save as template"
    assert_field "Name", with: "Song 1 process"
    save_screenshot Rails.root.join("tmp/screenshots/forms-template-mobile.png")
    fill_in "Name", with: "Intimate song"
    click_on "Save template"
    assert_text "Template saved"
    click_on "Use Intimate song"
    wait_for_turbo
    find("summary", text: "Structure").click
    assert_text "Final master"
    fill_in "Project name", with: "Open Window"
    click_on "Create project"
    assert_selector "h1", text: "Open Window"
    assert_no_text "Stereo master"
    within(".project-tabs") { click_on "Tasks", exact: true }
    find(".work-secondary > summary", text: "Structure & milestones", exact_text: true).click
    find(".project-options summary").click unless has_selector?(".project-options[open]", wait: 0)
    click_on "Save as template"
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    save_screenshot Rails.root.join("tmp/screenshots/template-mobile.png")
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "dark" } ])
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    save_screenshot Rails.root.join("tmp/screenshots/template-dark-mobile.png")
  end
end
