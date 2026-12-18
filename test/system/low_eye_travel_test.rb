require "application_system_test_case"

# @covers PROJECT_WORK.structure
class LowEyeTravelTest < ApplicationSystemTestCase
  test "task ownership and dates stay beside titles across surfaces and viewports" do
    studio = Studio.create!(name: "After Hours Studio")
    studio.memberships.create!(user: users(:one), default_studio: true)
    studio.memberships.create!(user: users(:two), display_name: "Mira Rao")
    project = studio.projects.create!(title: "Autumn sessions")
    person = studio.people.find_by!(user: users(:two))
    task = project.tasks.create!(title: "Agree the first mix", assignee: person, target_on: Date.new(2026, 11, 13), plan_actor: users(:one))
    simple = project.tasks.create!(title: "Collect the session notes")
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector "h1", text: studio.name
    output = Rails.root.join("tmp/screenshots/ui-rebuild")
    FileUtils.mkdir_p(output) unless ENV["CI"]
    matrix = ENV["CI"] ? [ [ 1440, 900, "light" ], [ 768, 900, "light" ], [ 390, 844, "dark" ] ] : [ [ 1440, 900 ], [ 1280, 900 ], [ 768, 900 ], [ 390, 844 ] ].product(%w[light dark]).map { |(w, h), t| [ w, h, t ] }
    matrix.each do |width, height, theme|
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: height, deviceScaleFactor: 1, mobile: width == 390)
      page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: width == 390)
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: theme } ])
      [ [ "studio-home", studio_path(studio, tasks_view: "open") ], [ "my-tasks", studio_tasks_path(studio) ], [ "project-tasks", work_studio_project_path(studio, project) ] ].each do |name, path|
        visit path
        row = find("[data-task-id='#{task.id}']", match: :first)
        within(row) do
          assert_selector ".task-assignee", text: "Mira"
          assert_selector ".task-due.has-date", text: "13 Nov"
          assert_selector ".task-comments-trigger"
        end
        assert page.evaluate_script("document.documentElement.scrollWidth <= innerWidth"), "#{name} overflows at #{width}"
        page.all(".task-check, .task-assignee, .task-due, .task-state, .row-action, .task-phase-control, .row-comments").each do |control|
          assert page.evaluate_script("arguments[0].getBoundingClientRect().width >= 44 && arguments[0].getBoundingClientRect().height >= 44", control), "#{name}: #{control[:class]} is below 44px"
        end
        title = name == "project-tasks" ? ".mention-field" : ".studio-task-copy"
        if width >= 768
          assert page.evaluate_script(<<~JS, row, title), "#{name}: title and ownership are too far apart"
            (() => {
            const row = arguments[0], title = row.querySelector(arguments[1]).getBoundingClientRect(), owner = row.querySelector('.task-assignee').getBoundingClientRect(), due = row.querySelector('.task-due').getBoundingClientRect(), comments = row.querySelector('.task-comments-trigger').getBoundingClientRect();
            return owner.left - title.right >= 0 && owner.left - title.right <= 10 && due.left - owner.right <= 10 && Math.abs(owner.top - due.top) < 2 && comments.left - due.right >= 0 && comments.left - due.right <= 10
          })()
          JS
        else
          assert page.evaluate_script("Math.abs(arguments[0].querySelector(arguments[1]).getBoundingClientRect().left - arguments[0].querySelector('.task-assignee').getBoundingClientRect().left) < 2", row, title), "Mobile ownership must align with title"
        end
        if !ENV["CI"] && (width == 1440 || (width == 390 && name == "studio-home"))
          save_screenshot output.join("low-eye-travel-#{name}-#{width}-#{theme}.png")
        end
        if width == 1440 && theme == "light" && name == "studio-home"
          find("[data-task-id='#{simple.id}']", match: :first).hover
          assert_equal "1", page.evaluate_script("getComputedStyle(arguments[0]).opacity", find("[data-task-id='#{simple.id}'] .task-due", match: :first))
          save_screenshot output.join("low-eye-travel-studio-home-hover-1440-light.png") unless ENV["CI"]
        end
      end
    end
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: false)
    visit studio_path(studio, tasks_view: "open")
    within("[data-task-id='#{simple.id}']", match: :first) { find("select[aria-label='Assigned to'] option[value='#{person.id}']").select_option }
    assert_selector "[data-task-id='#{simple.id}'] .task-assignee-name", text: "Mira"
    assert_equal person.id, simple.reload.assignee_id
    visit studio_project_path(studio, project)
    assert_selector ".home-task-copy", text: /Agree the first mix.*Mira.*13 Nov/m
  end
end
