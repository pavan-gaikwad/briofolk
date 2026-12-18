require "application_system_test_case"

class StudioFeedbackBrowserTest < ApplicationSystemTestCase
  test "budget shared engagement and a separate studio identity" do
    studio = Studio.create!(name: "New sound")
    studio.memberships.create!(user: users(:one))
    project = studio.projects.create!(title: "First song")
    other = studio.projects.create!(title: "Second song")
    visit new_session_path
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    page.current_window.resize_to(1440, 1000)
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "light" } ])
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector "button[aria-label='Account menu']"
    visit edit_studio_project_path(studio, project)
    fill_in "Overall budget (USD)", with: "50000"
    click_on "Save project"
    assert_selector "h1", text: "First song"
    visit studio_project_money_entries_path(studio, project)
    assert_selector ".project-budget-card", text: "50,000.00"
    visit new_studio_project_engagement_path(studio, project)
    fill_in "Name", with: "Sam Bass"
    fill_in "Email address", with: "sam@example.test"
    fill_in "Role / engagement name", with: "Bass for two songs"
    fill_in "Agreed amount", with: "18000"
    check "Second song"
    assert_no_field "Custom amount for First song"
    select "Custom amounts", from: "Split the agreed cost"
    fill_in "Custom amount for First song", with: "10000"
    fill_in "Custom amount for Second song", with: "8000"
    save_screenshot Rails.root.join("tmp/screenshots/shared-engagement-desktop.png")
    click_on "Save engagement"
    assert_selector "h1", text: "Bass for two songs"
    assert_text "USD 10,000.00"
    visit studio_project_money_entries_path(studio, other)
    assert_selector ".money-row-values", text: "8,000.00"
    visit edit_studio_path(studio)
    fill_in "Your name here", with: "Mira Music"
    fill_in "Your studio email", with: "mira@music.example"
    within("form[action='#{studio_identity_path(studio, kind: 'personal')}']") { click_on "Save and verify" }
    assert_text "Verification email sent"
    assert_text "Awaiting verification"
    token_url = URI.parse(ActionMailer::Base.deliveries.last.body.decoded[/http\S+/])
    visit token_url.request_uri
    click_on "Verify email"
    assert_text "Email verified for New sound"
    assert_field "Your studio email", with: "mira@music.example"
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    assert page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "dark" } ])
    page.execute_script("document.getElementById('personal_address').scrollIntoView({block: 'center'})")
    save_screenshot Rails.root.join("tmp/screenshots/studio-identities-mobile.png")
    visit studio_project_path(studio, project)
    assert_no_selector ".overview-money"
    assert page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")
    save_screenshot Rails.root.join("tmp/screenshots/project-budget-mobile.png")
  end
end
