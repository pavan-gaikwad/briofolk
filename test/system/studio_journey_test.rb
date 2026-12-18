require "application_system_test_case"

# @covers STUDIO_FOUNDATION.shell
# @covers STUDIO_FOUNDATION.signup
# @covers STUDIO_FOUNDATION.sessions
class StudioJourneyTest < ApplicationSystemTestCase
  test "studio cards wrap long names and open their workspace" do
    [ "After Hours", "Field Notes", "A small creative studio with a very long name" ].each do |name|
      Studio.create!(name: name).memberships.create!(user: users(:one))
    end
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector "button[aria-label='Account menu']"
    visit studios_path
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "light" } ])
    assert_selector ".studio-card", count: 3
    assert_no_overflow
    save_screenshot Rails.root.join("tmp/screenshots/studio-cards-desktop.png")
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "dark" } ])
    assert_no_overflow
    save_screenshot Rails.root.join("tmp/screenshots/studio-cards-mobile.png")
    find(".card-link[aria-label='After Hours']").click
    wait_for_turbo
    assert_selector "h1", text: "After Hours"
  end

  test "default switches replace each other and persist across sign in in responsive themes" do
    user = users(:one)
    [ "Field Notes", "After Hours", "The small creative studio with a very long name" ].each do |name|
      Studio.create!(name: name).memberships.create!(user: user)
    end
    visit new_session_path
    fill_in "Email address", with: user.email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_current_path studios_path
    find("[role=switch][aria-label='Set Field Notes as default studio']").click
    wait_for_turbo
    assert_selector "[role=switch][aria-checked=true]", count: 1
    find("[role=switch][aria-label='Set After Hours as default studio']").click
    wait_for_turbo
    assert_selector "button[aria-label='Remove After Hours as default studio'][aria-checked=true]"
    assert_selector "button[aria-label='Set Field Notes as default studio'][aria-checked=false]"
    assert_selector "[role=switch][aria-checked=true]", count: 1
    FileUtils.mkdir_p(Rails.root.join("tmp/screenshots/ui-rebuild"))
    [ 1440, 390 ].each do |width|
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: 1000, deviceScaleFactor: 1, mobile: width == 390)
      %w[light dark].each do |theme|
        page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: theme } ])
        assert_no_overflow
        assert page.evaluate_script("[...document.querySelectorAll('[role=switch]')].every(el => el.getBoundingClientRect().height >= 44 && el.getBoundingClientRect().width >= 44)")
        save_screenshot Rails.root.join("tmp/screenshots/ui-rebuild/studios-directory-#{width}-#{theme}.png")
      end
    end
    find(".app-sidebar > summary").click unless has_selector?("button[aria-label='Account menu']", visible: true, wait: 0)
    click_on "Account menu"
    click_on "Sign out"
    fill_in "Email address", with: user.email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector "h1", text: "After Hours"
    assert_selector ".page-heading [role=switch][aria-checked=true]"
    find("[role=switch][aria-label='Remove After Hours as default studio']").click
    wait_for_turbo
    assert_selector ".page-heading [role=switch][aria-checked=false]"
    find(".app-sidebar > summary").click unless has_selector?(".sidebar-studio-switcher", visible: true, wait: 0)
    find(".sidebar-studio-switcher").click
    wait_for_turbo
    assert_selector "h1", text: "Your studios"
    assert_selector "[role=switch][aria-checked=true]", count: 0
  end

  test "create studio invite core and return with responsive themes" do
    visit new_registration_path
    assert_selector "h1", text: "Bring your people."
    assert_no_overflow
    save_screenshot Rails.root.join("tmp/screenshots/signup-desktop.png")
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    assert_equal 390, page.evaluate_script("window.innerWidth")
    assert_no_overflow
    fill_in "Your name", with: "Nila Shah"
    fill_in "Email address", with: "nila@example.test"
    fill_in "Studio name", with: "After Hours"
    fill_in "Password", with: "a long studio password", exact: true
    fill_in "Confirm password", with: "a long studio password"
    click_on "Create studio"
    assert_selector "h1", text: "After Hours"
    assert_selector ".core-team button[title='Nila Shah (you)']"
    assert_no_overflow
    save_screenshot Rails.root.join("tmp/screenshots/studio-mobile.png")
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "dark" } ])
    assert_equal "rgb(24, 24, 23)", page.evaluate_script("getComputedStyle(document.body).backgroundColor")
    assert_no_overflow
    save_screenshot Rails.root.join("tmp/screenshots/studio-dark-mobile.png")
    click_on "Invite core member"
    assert_selector "[popover]:popover-open", text: "Core team"
    assert_no_overflow
    save_screenshot Rails.root.join("tmp/screenshots/core-team-dark-mobile.png")
    click_on "Close", exact: true
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    page.current_window.resize_to(1440, 1000)
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "light" } ])
    click_on "Invite core member"
    fill_in "Collaborator's email", with: "arun@example.test"
    click_on "Invite collaborator"
    click_on "Invite core member"
    assert_selector ".pending", text: "arun@example.test"
    click_on "Close", exact: true
    save_screenshot Rails.root.join("tmp/screenshots/studio-desktop.png")
    find(".sidebar-admin summary").click unless has_selector?(".sidebar-admin[open]", wait: 0)
      click_on "Studio settings"
    fill_in "Studio name", with: "After Hours Studio"
    click_on "Save changes"
    assert_selector "h1", text: "After Hours Studio"
    click_on "Account menu"
    click_on "Sign out"
    fill_in "Email address", with: "nila@example.test"
    fill_in "Password", with: "a long studio password"
    click_button "Sign in"
    assert_selector "h1", text: "After Hours Studio"
    assert_no_overflow
  end

  # @covers STUDIO_FOUNDATION.invites
  test "invited collaborator registers and explicitly accepts" do
    studio = Studio.create!(name: "Open Window")
    studio.memberships.create!(user: users(:one))
    invitation = studio.invitations.new(email_address: "collaborator@example.test")
    token = invitation.issue
    visit invitation_path(token: token)
    click_on "Create account to join"
    fill_in "Your name", with: "Asha Menon"
    assert_field "Email address", with: "collaborator@example.test", readonly: true
    fill_in "Password", with: "a long studio password", exact: true
    fill_in "Confirm password", with: "a long studio password"
    click_button "Create account"
    assert_selector "h1", text: "Join Open Window."
    click_button "Accept invitation"
    assert_selector "h1", text: "Open Window"
    assert_selector ".core-team button[title='Asha Menon (you)']"
    click_on "Account menu"
    click_on "Sign out"
    visit invitation_path(token: token)
    assert_selector "h1", text: "This page isn't available."
    visit new_session_path
    page.find("body").send_keys(:tab)
    assert_equal "Skip to content", page.evaluate_script("document.activeElement.textContent")
  end

  private
    def assert_no_overflow
      assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    end
end
