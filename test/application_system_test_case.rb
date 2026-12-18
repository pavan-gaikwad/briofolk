require "test_helper"

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  module CdpViewportSync
    def execute_cdp(cmd, **params)
      if cmd == "Emulation.setDeviceMetricsOverride" && params[:width] && params[:height]
        params = { positionX: 0, positionY: 0, dontSetVisibleSize: false }.merge(params)
        return super(cmd, **params).tap do
          execute_async_script("requestAnimationFrame(() => requestAnimationFrame(arguments[0]))")
          super("Input.dispatchMouseEvent", type: "mouseMoved", x: 0, y: 0)
        end
      end
      super(cmd, **params)
    end
  end

  module Chrome158StorageReset
    def execute_cdp(cmd, **params)
      super
    rescue Selenium::WebDriver::Error::InvalidArgumentError
      raise unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"
      super("Network.clearBrowserCookies")
      origin = Capybara.current_session.server&.base_url
      super(cmd, **params.merge(origin: origin)) if origin
    end
  end
  Capybara::Selenium::Driver::ChromeDriver.prepend(Chrome158StorageReset)

  driven_by :selenium, using: :headless_chrome, screen_size: [ 1440, 1200 ] do |options|
    options.add_argument("--window-size=1440,1200")
    options.add_argument("--screen-info={1440x1200}")
  end
  Capybara.default_max_wait_time = 5

  setup do
    browser = page.driver.browser
    browser.singleton_class.prepend(CdpViewportSync) unless browser.is_a?(CdpViewportSync)
    browser.execute_cdp("Page.bringToFront")
    browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: false)
    page.current_window.resize_to(1440, 1200) unless page.current_window.size == [ 1440, 1200 ]
    browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "light" } ])
  end

  def visit(...)
    super
    wait_for_turbo
    page.driver.browser.execute_cdp("Input.dispatchMouseEvent", type: "mouseMoved", x: 0, y: 0)
  end

  def fill_in(...)
    wait_for_turbo
    super
  end

  def click_on(...)
    wait_for_turbo
    super.tap { wait_for_turbo unless alert_open? }
  end

  def click_button(...)
    wait_for_turbo
    super.tap { wait_for_turbo }
  end

  def click_link(...)
    wait_for_turbo
    super.tap { wait_for_turbo }
  end

  private
    # Turbo can clear aria-busy before its visit has finished rendering.
    def wait_for_turbo
      # Let click handlers, font metrics and navigation begin before checking readiness.
      page.driver.browser.execute_async_script("const done = arguments[0]; document.fonts.ready.then(() => requestAnimationFrame(() => requestAnimationFrame(done)))")
      Selenium::WebDriver::Wait.new(timeout: Capybara.default_max_wait_time).until do
        page.evaluate_script("!document.querySelector(\"[aria-busy='true'], html[data-turbo-preview]\") && (!document.querySelector(\"script[type='importmap']\") || (Boolean(window.Turbo) && Boolean(window.Stimulus))) && (!window.Turbo?.navigator?.formSubmission || window.Turbo.navigator.formSubmission.state === 'stopped') && !window.Turbo?.navigator?.currentVisit && !window.Turbo?.session?.view?.renderPromise && [...document.querySelectorAll('[data-controller]')].every(element => element.dataset.controller.split(/\\s+/).every(identifier => window.Stimulus?.controllers.some(controller => controller.element === element && controller.identifier === identifier)))")
      end
    end

    def alert_open?
      page.driver.browser.switch_to.alert
      true
    rescue Selenium::WebDriver::Error::NoSuchAlertError
      false
    end
end
