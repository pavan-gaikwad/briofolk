require "application_system_test_case"

# @covers PROJECT_WORK.templates
# @covers STUDIO_FOUNDATION.shell
class ProjectIdentityTest < ApplicationSystemTestCase
  test "project identity and task hierarchy across themes and viewports" do
    studio = Studio.create!(name: "After Hours Studio")
    studio.memberships.create!(user: users(:one), default_studio: true)
    studio.memberships.create!(user: users(:two), display_name: "Mira Rao")
    Template.install_starters!
    template = Template.find_by!(key: "song", studio_id: nil)
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    visit new_studio_project_path(studio, template_id: template.id)
    assert_checked_field "project_icon_music", visible: :all
    fill_in "Project name", with: "Autumn sessions"
    find('label[for="project_icon_microphone"]').click
    Capybara.using_wait_time(15) do
      click_button "Create project"
      assert_selector "h1", text: "Autumn sessions"
    end
    project = studio.projects.find_by!(title: "Autumn sessions")
    assert_equal "microphone", project.icon
    assert_selector '.sidebar-projects use[href$="#microphone-fill"]', visible: :all
    visit edit_studio_project_path(studio, project)
    find('label[for="project_icon_music"]').click
    find("summary", text: "Project details", exact_text: true).click
    fill_in "Format", with: "Live EP"
    Capybara.using_wait_time(15) do
      click_button "Save project"
      assert_selector "h1", text: "Autumn sessions"
    end
    assert_equal "music", project.reload.icon
    assert_equal "Live EP", project.context.fetch("values")["Format"]
    studio.projects.create!(title: "Sleeve & print", icon: "palette")
    person = studio.people.find_by!(user: users(:two))
    project.tasks.create!(title: "Agree the first mix", assignee: person, plan_actor: users(:one), target_on: studio.today - 1)
    project.tasks.create!(title: "Collect the session notes")
    output = Rails.root.join("tmp/screenshots/ui-rebuild")
    FileUtils.mkdir_p(output) unless ENV["CI"]
    matrix = ENV["CI"] ? [ [ 1440, 900, "light" ], [ 390, 844, "dark" ] ] : [ [ 1440, 900 ], [ 390, 844 ] ].product(%w[light dark]).map { |(w, h), t| [ w, h, t ] }
    matrix.each do |width, height, theme|
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: height, deviceScaleFactor: 1, mobile: width == 390)
      page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: width == 390)
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: theme } ])
      visit studio_path(studio, tasks_view: "open")
      assert_selector 'section[aria-label="Tasks across projects"] h2', text: "Tasks across projects"
      assert_no_selector "#primary-navigation a", text: "Inbox"
      assert_selector ".toolbar-updates a", count: 2
      assert_selector '.task-assignee-pill[aria-label="Assignee: Mira Rao"]', text: "Mira"
      assert_selector ".task-assignee-pill:not(.is-assigned)"
      assert_selector '.project-monogram use[href$="#music-bold"]', visible: :all
      assert_selector '.project-monogram use[href$="#palette-bold"]', visible: :all
      assert_no_overflow
      page.all(".task-assignee-button, .project-favorite, .task-check").each do |target|
        assert page.evaluate_script("arguments[0].getBoundingClientRect().width >= 44 && arguments[0].getBoundingClientRect().height >= 44", target)
      end
      save_screenshot output.join("studio-home-#{width}-#{theme}.png") unless ENV["CI"]
      if width == 1440
        link = find(".project-card.compact-project .card-link", match: :first)
        link.hover
        assert_equal "rgba(0, 0, 0, 0)", page.evaluate_script("getComputedStyle(arguments[0]).backgroundColor", link)
        assert_equal "999px", page.evaluate_script("getComputedStyle(arguments[0].closest('.compact-project')).borderRadius", link)
        save_screenshot output.join("project-pill-hover-1440-#{theme}.png") unless ENV["CI"]
        if theme == "light"
          find(".app-sidebar > summary").click
          assert_selector ".app-sidebar[data-collapsed]"
          save_screenshot output.join("sidebar-collapsed-icons-1440-light.png") unless ENV["CI"]
          find(".app-sidebar > summary").click
        end
      end
      visit studio_tasks_path(studio)
      assert_selector 'section[aria-label="My tasks"]'
      visit new_studio_project_path(studio, template_id: template.id)
      assert_no_overflow
      page.all(".project-icon-option").each do |target|
        assert page.evaluate_script("arguments[0].getBoundingClientRect().width >= 44 && arguments[0].getBoundingClientRect().height >= 44", target)
      end
      save_screenshot output.join("project-icon-picker-1440-light.png") if width == 1440 && theme == "light" && !ENV["CI"]
    end
  end

  private
    def assert_no_overflow
      assert page.evaluate_script("document.documentElement.scrollWidth <= innerWidth"), "Page overflows horizontally"
    end
end
