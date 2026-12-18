require "application_system_test_case"

class SidebarTest < ApplicationSystemTestCase
  test "navigation follows the studio and remembers collapse with accessible mobile disclosure" do
    studio = Studio.create!(name: "Fieldwork Studio")
    studio.memberships.create!(user: users(:one))
    visit new_session_path
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    page.current_window.resize_to(1440, 1000)
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "light" } ])
    assert_no_selector ".app-sidebar"
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector "h1", text: "Fieldwork Studio"
    visit studio_path(studio)
    assert_selector ".app-sidebar[open]"
    assert_selector '.sidebar-link[aria-current="page"] .icon-fill'
    assert_no_selector '.sidebar-link[aria-current="page"] .icon-bold'
    assert_selector '.sidebar-link:not([aria-current="page"]) .icon-bold'
    assert_no_selector '.sidebar-link:not([aria-current="page"]) .icon-fill'
    assert page.evaluate_script("document.querySelector('.sidebar-link[aria-current=page] .icon-fill').getBBox().width > 0")
    assert_selector ".app-sidebar > summary img[src='/briofolk-mark.svg']"
    assert_no_selector "main .breadcrumbs"
    assert_selector "a", text: "Studio settings", count: 1, visible: :all
    within "#primary-navigation" do
      assert_selector "a[aria-current='page']", text: "Home"
      find(".sidebar-admin summary").click unless has_selector?(".sidebar-admin[open]", wait: 0)
      click_link "Clients", exact: true
    end
    assert_selector "h1", text: "Clients"
    assert_selector ".sidebar-link[aria-current='page']", text: "Clients"
    wait_for_turbo
    find(".app-sidebar > summary").click
    assert_selector ".app-sidebar[data-collapsed]"
    assert_selector ".sidebar-link .icon", count: 10
    within "#primary-navigation" do
      click_link "People", exact: true
    end
    assert_selector "h1", text: "People"
    assert_selector ".app-sidebar[data-collapsed]"
    assert_selector ".sidebar-link[aria-current='page'][title='People'] .icon"
    click_on "Account menu"
    assert_selector "#account-menu:popover-open"
    assert page.evaluate_script("document.getElementById('account-menu').getBoundingClientRect().left < 100")
    find("button[aria-label='Account menu']").send_keys(:escape)
    save_screenshot Rails.root.join("tmp/screenshots/sidebar-collapsed.png")
    page.refresh
    assert_selector ".app-sidebar[data-collapsed]"
    assert_selector ".sidebar-link .icon", count: 10
    %w[Messages Files].each do |hub|
      within("#primary-navigation") { click_link hub, exact: true }
      assert_selector "h1", exact_text: hub
      assert_selector ".app-sidebar[data-collapsed] .sidebar-link[aria-current='page'][title='#{hub}'] .icon"
    end
    find(".app-sidebar > summary").send_keys(:enter)
    assert_selector ".app-sidebar[open]:not([data-collapsed])"
    assert_selector ".workspace-toolbar a[aria-label='Notifications (0)']", count: 1
    click_on "Account menu"
    assert_selector "#account-menu:popover-open", text: users(:one).email_address
    find("button[aria-label='Account menu']").send_keys(:escape)
    assert_no_selector "#account-menu:popover-open"
    assert_selector ".app-sidebar[open]:not([data-collapsed])"
    save_screenshot Rails.root.join("tmp/screenshots/sidebar-desktop.png")

    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    assert_no_selector ".app-sidebar[open]"
    assert_no_selector ".sidebar-link", visible: true
    %w[light dark].each do |theme|
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: theme } ])
      find(".app-sidebar > summary").click
      assert_selector ".app-sidebar[open]"
      assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
      save_screenshot Rails.root.join("tmp/screenshots/sidebar-mobile-#{theme}.png")
      click_on "Account menu"
      assert_selector "#account-menu:popover-open", text: users(:one).email_address
      find("button[aria-label='Account menu']").send_keys(:escape)
      assert_no_selector "#account-menu:popover-open"
      assert_selector ".app-sidebar[open]"
      find(".app-sidebar > summary").send_keys(:escape)
      assert_no_selector ".app-sidebar[open]"
      assert_equal "SUMMARY", page.evaluate_script("document.activeElement.tagName")
      assert_selector ".app-sidebar > summary img[src='/briofolk-mark.svg']"
    end
    find(".app-sidebar > summary").click
    click_on "Account menu"
    click_on "Sign out"
    assert_selector "h1", text: "Sign in"
    assert_no_selector ".app-sidebar"
  end
end
