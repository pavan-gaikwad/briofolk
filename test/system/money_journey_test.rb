require "application_system_test_case"

# @covers MONEY_TRACKING.ui
# @covers MONEY_TRACKING.lines
# @covers MONEY_TRACKING.settlements
# @covers MONEY_TRACKING.rollups
class MoneyJourneyTest < ApplicationSystemTestCase
  test "plan a fee pay in parts reverse an error and inspect parent money" do
    studio = Studio.create!(name: "Open Window")
    studio.memberships.create!(user: users(:one))
    parent = studio.projects.create!(title: "EP")
    project = studio.projects.create!(title: "River", parent: parent)
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector "button[aria-label='Account menu']"
    visit studio_project_path(studio, project)
    find(".project-tabs-more summary").click
    click_on "Money", exact: true
    click_on "Add money record"
    assert_field "Record name"
    save_screenshot Rails.root.join("tmp/screenshots/forms-money.png")
    fill_in "Record name", with: "Mix fee"
    fill_in "Planned / estimated amount", with: "12000"
    fill_in "Committed cost / expected income", with: "10000"
    fill_in "Due date", with: Date.current
    click_on "Save money record"
    assert_selector "h1", text: "Mix fee"
    fill_in "Amount", with: "4000"
    fill_in "Reference or note", with: "First transfer"
    click_on "Record settlement"
    assert_text "Settlement recorded."
    assert_selector ".money-grid", text: "USD 6,000.00"
    fill_in "Amount", with: "6000"
    click_on "Record settlement"
    assert_text "Settlement recorded."
    assert_selector ".money-grid", text: "USD 0.00"
    first("summary", text: "Correct this settlement").click
    within first("main details[open]") do
      fill_in "Reason for reversal", with: "Recorded before the transfer cleared"
      click_on "Reverse settlement"
    end
    assert_text "Settlement reversed."
    assert_text "Recorded before the transfer cleared"
    assert_selector ".money-grid", text: "USD 6,000.00"
    click_on "Edit money record"
    fill_in "Planned / estimated amount", with: "12500"
    fill_in "Reason for this change", with: "Updated mix estimate"
    click_on "Save money record"
    assert_text "Updated mix estimate"
    visit studio_project_money_entries_path(studio, parent)
    assert_no_text "Mix fee"
    assert_selector ".money-summary .card", count: 3
    click_on "Including contained projects"
    assert_selector ".money-table tbody tr", text: "Mix fee"
    assert_selector ".money-grid", text: "USD 10,000.00"
    assert_no_overflow
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 1440, height: 1000, deviceScaleFactor: 1, mobile: false)
    assert_selector ".money-summary .card", count: 3
    save_screenshot Rails.root.join("tmp/screenshots/money-desktop.png")
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    assert_no_overflow
    save_screenshot Rails.root.join("tmp/screenshots/money-mobile.png")
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "dark" } ])
    assert_no_overflow
    save_screenshot Rails.root.join("tmp/screenshots/money-dark-mobile.png")
    find(".money-filter-disclosure summary").click
    select "Income", from: "Type"
    click_on "Filter records"
    assert_no_text "Mix fee"
    assert_selector ".money-grid", text: "USD 10,000.00"
    assert_selector ".money-empty", text: "No matching records"
    click_on "Clear filters"
    assert_selector ".money-table tbody tr", text: "Mix fee"
    page.execute_script("document.querySelector('.money-records').scrollIntoView({block: 'start'})")
    save_screenshot Rails.root.join("tmp/screenshots/money-table-dark-mobile.png")
    assert_no_overflow
  end

  private
    def assert_no_overflow
      assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    end
end
