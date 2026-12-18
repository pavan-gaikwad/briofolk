require "application_system_test_case"

# @covers PUBLIC_MARKETING.landing
# @covers PUBLIC_MARKETING.pricing
class PublicPagesDesignTest < ApplicationSystemTestCase
  test "public pages fit desktop and mobile in both themes and sign in still works" do
    browser = page.driver.browser
    [ [ 1440, 1000, "light" ], [ 1440, 1000, "dark" ], [ 390, 844, "light" ], [ 390, 844, "dark" ] ].each do |width, height, theme|
      mobile = width < 640
      browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: height, deviceScaleFactor: 1, mobile: mobile)
      browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: mobile)
      browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: theme } ])
      visit root_path
      assert_selector "h1", text: "Briofolk"
      assert_equal width, page.evaluate_script("innerWidth")
      assert page.evaluate_script("getComputedStyle(document.querySelector('.letter-body')).fontFamily.includes('Source Serif 4')")
      assert page.evaluate_script("document.querySelector('.landing-backdrop img').complete && document.querySelector('.landing-backdrop img').naturalWidth > 0")
      assert page.evaluate_script(<<~JS)
        [...document.querySelectorAll('.landing-letter a, .landing-letter button')]
          .filter(element => element.getClientRects().length)
          .every(element => element.offsetWidth >= 44 && element.offsetHeight >= 44)
      JS
      assert page.evaluate_script("performance.getEntriesByType('resource').every(entry => new URL(entry.name).origin === location.origin)")
      assert page.evaluate_script("document.querySelector('.letter-actions').getBoundingClientRect().bottom <= innerHeight - 16")
      assert_no_horizontal_overflow
      save_screenshot Rails.root.join("tmp/screenshots/landing-#{width}-#{theme}.png")

      within ".letter-actions" do
        click_link "Hosted & Setup", exact: true
      end
      assert_selector "h1", text: "Run it yourself for free, or have us host it."
      assert_selector ".public-topbar .public-signup", visible: mobile ? :hidden : :visible
      assert page.evaluate_script("new Set([...document.querySelectorAll('.public-topbar nav a')].filter(a => a.offsetHeight).map(a => a.offsetTop)).size === 1")
      assert page.evaluate_script(<<~JS)
        [...document.querySelectorAll('.public-topbar a, .pricing-page a, .pricing-page button')]
          .filter(element => element.getClientRects().length)
          .every(element => element.offsetWidth >= 44 && element.offsetHeight >= 44)
      JS
      assert_selector "head script[type='application/ld+json']", count: 1, visible: :all
      assert page.evaluate_script(<<~JS)
        JSON.parse(document.querySelector('script[type="application/ld+json"]').textContent)
          ['@graph'].some(node => node['@type'] === 'WebPage' && node.url === location.href)
      JS
      assert page.evaluate_script("getComputedStyle(document.querySelector('.pricing-heading h1')).fontFamily.includes('Source Serif 4')")
      assert_selector ".pricing-plan", text: "FSL-1.1"
      assert_selector ".pricing-plan h2", text: "Self-Hosted"
      assert_selector ".pricing-plan", text: "Free"
      assert_selector ".pricing-managed h2", text: "Managed & Custom"
      assert_selector ".pricing-managed", text: "Custom"
      assert_link "Self-host on GitHub", href: MarketingHelper::GITHUB_REPO_URL
      assert_link "Email hello@briofolk.com", href: "mailto:hello@briofolk.com?subject=Briofolk%20Hosted%20%2F%20Setup%20Inquiry"
      assert_no_horizontal_overflow
      save_screenshot Rails.root.join("tmp/screenshots/pricing-#{width}-#{theme}.png")

      visit new_session_path
      assert_selector "h1", text: "Sign in"
      assert_link "Forgot password?", href: new_password_path
      assert_link "Email me a guest room link", href: new_guest_return_path
      assert_no_horizontal_overflow
      save_screenshot Rails.root.join("tmp/screenshots/login-#{width}-#{theme}.png")
    end
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector ".app-sidebar"
  ensure
    browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: false)
    browser.execute_cdp("Emulation.setEmulatedMedia", features: [])
  end

  test "marketing controls have no movement when reduced motion is enabled" do
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-reduced-motion", value: "reduce" } ])
    visit root_path
    assert page.evaluate_script(<<~JS)
      [...document.querySelectorAll('.landing-letter a, .landing-letter button')]
        .every(element => getComputedStyle(element).transitionDuration === '0s')
    JS
  ensure
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [])
  end

  private
    def assert_no_horizontal_overflow
      assert page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")
    end
end
