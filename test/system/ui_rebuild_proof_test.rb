require "application_system_test_case"
require "json"

class UiRebuildProofTest < ApplicationSystemTestCase
  test "rebuilt surfaces fit both viewports and themes" do
    studio = Studio.create!(name: "Demo · After Hours Audio")
    studio.memberships.create!(user: users(:one), default_studio: true)
    studio.memberships.create!(user: users(:two), display_name: "Mira Rao")
    Studio.create!(name: "Field Notes").memberships.create!(user: users(:one))
    project = studio.projects.create!(title: "The autumn sessions", mission: "A live record of songs made together. Keep the room, the performances, and the people at the heart of it.")
    other = studio.projects.create!(title: "Sleeve & print", mission: "Artwork and a short run for the release.")
    task = project.tasks.create!(title: "Agree the first mix", target_on: Date.current + 3, plan_actor: users(:one))
    project.tasks.create!(title: "Collect the session notes", status: "done")
    project.artifacts.create!(url: "https://example.com/session-notes")
    Conversation.group_for(project).messages.create!(body: "First mix is ready. Leave your notes before the next session.", user: users(:one))
    other.tasks.create!(title: "Review the sleeve proof")
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector "h1", text: studio.name
    output = Rails.root.join("tmp/screenshots/ui-rebuild")
    FileUtils.mkdir_p(output)
    proof = []
    matrix = ENV["CI"] ? [ [ 1440, 900, "light" ], [ 390, 844, "dark" ] ] : [ [ 1440, 900 ], [ 390, 844 ] ].product(%w[light dark]).map { |(w, h), t| [ w, h, t ] }
    matrix.each do |width, height, theme|
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: height, deviceScaleFactor: 1, mobile: width == 390)
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: theme } ])
      if true
        capture = lambda do |name|
          wait_for_turbo
          # Wait for CSS entry transitions before measuring and capturing.
          page.driver.browser.execute_async_script("Promise.all(document.getAnimations().map(a => a.finished.catch(() => {}))).then(arguments[0])")
          dimensions = page.evaluate_script("({scroll: document.documentElement.scrollWidth, viewport: innerWidth})")
          assert_operator dimensions["scroll"], :<=, dimensions["viewport"], "#{name} #{width} #{theme} overflows"
          assert_equal (theme == "light" ? "#f7f6f3" : "#181817"), page.evaluate_script("getComputedStyle(document.documentElement).getPropertyValue('--bg').trim()")
          page.all(".toolbar-context button, .toolbar-context summary, .task-check, .row-action, .project-favorite, .grammar-triggers button, .chat-mention-button, .toast-dismiss, .toast-action, .task-filters .button, .toolbar-updates .icon-button, .task-side-tags a, .task-phase-control select, .activity-filter .button", visible: true).each do |check|
            assert page.evaluate_script("arguments[0].getBoundingClientRect().width >= 44 && arguments[0].getBoundingClientRect().height >= 44", check), "#{name} #{width} #{theme}: #{check[:class]} target is smaller than 44px"
          end
          page.all(".studio-bento .task-filters, .studio-tasks-page .task-filters").each do |tabs|
            assert page.evaluate_script("new Set([...arguments[0].children].map(tab => tab.offsetTop)).size === 1", tabs), "Tabs must stay on one row"
          end
          page.all(".editor-add-task input[name='work_item[title]']").each do |input|
            assert_operator page.evaluate_script("arguments[0].getBoundingClientRect().width", input), :>=, 100, "Composer input must remain visible"
          end
          page.all(".task-tag-pill").each do |pill|
            assert_operator page.evaluate_script("arguments[0].getBoundingClientRect().height", pill), :<, 30, "Badges must stay compact inside their touch targets"
            assert_equal "ellipsis", page.evaluate_script("getComputedStyle(arguments[0]).textOverflow", pill)
          end
          if width == 390 && %w[studio-home my-tasks].include?(name)
            page.all(".studio-task-copy").each do |copy|
              assert_operator page.evaluate_script("arguments[0].getBoundingClientRect().width", copy), :>=, 200, "Mobile task titles need reading room"
            end
          end
          if name == "project-task-panel" && width == 1440
            assert page.evaluate_script("document.querySelector('#task-comments-heading').getBoundingClientRect().bottom < innerHeight"), "Comments should be above the fold"
          end
          save_screenshot output.join("#{name}-#{width}-#{theme}.png") unless ENV["CI"]
          proof << { screen: name, width: width, height: height, theme: theme, dimensions: dimensions, touch_targets_compliant: true }
        end
        visit studio_path(studio)
        assert_selector ".toolbar-context .page-heading [role=switch][aria-checked=true]"
        heading = find(".toolbar-heading h1")
        assert_equal studio.name, heading[:title]
        assert page.evaluate_script("arguments[0].getBoundingClientRect().right <= document.querySelector('.studio-search').getBoundingClientRect().left", heading) if width == 1440
        capture.call("studio-home")
        capture.call("toolbar-long-studio")
        find(".toolbar-context [popovertarget='core-team-panel']", match: :first).click
        assert_selector "#core-team-panel:popover-open"
        within("#core-team-panel") { click_button "Close" }
        assert_no_selector "#core-team-panel:popover-open"
        if (width == 1440 && theme == "light") || (width == 390 && theme == "dark")
          fill_in "Add task", with: "This is a test @Mira"
          within(".mention-picker") { find("button[data-person-id='#{studio.people.find_by!(user: users(:two)).id}']").click }
          find_field("Add task").send_keys("#Sleeve")
          within(".grammar-picker") { click_button "#Sleeve & print" }
          assert_selector ".mention-inline-pill", text: "@Mira Rao", visible: false
          assert_selector ".grammar-pill", text: "#Sleeve & print"
          assert_no_selector ".mention-picker:not([hidden])"
          capture.call("quick-add-tagged")
          visit studio_path(studio)
        end
        if width == 390
          within(".mobile-tabbar") { click_link "Projects" }
          assert_selector ".project-directory-list .project-favorite", count: 2
          capture.call("studio-home-projects")
          within(".mobile-tabbar") { click_link "Tasks" }
        else
          page.execute_script("arguments[0].scrollIntoView({block: 'start'})", find(".projects-panel"))
          assert_selector ".projects-panel .project-favorite", count: 2
          capture.call("studio-home-projects")
        end
        page.execute_script("arguments[0].scrollIntoView({block: 'center'})", find("#studio-new-task-title"))
        fill_in "Add task", with: "Book room #"
        assert_selector ".grammar-picker:not([hidden])"
        capture.call("project-autocomplete")
        find("#studio-new-task-title").send_keys(:escape)
        fill_in "Add task", with: "Book room !"
        assert_selector ".grammar-picker:not([hidden])"
        capture.call("date-autocomplete")
        page.execute_script('window.dispatchEvent(new CustomEvent("toast:show", {detail: {message: "Task deleted.", onUndo: () => true}}))')
        assert_selector ".toast-region .toast", text: "Task deleted."
        capture.call("bottom-left-toast")
        visit studio_tasks_path(studio)
        assert_no_selector "p[role=alert]"
        assert_no_selector ".studio-tasks.card"
        capture.call("my-tasks")
        visit studio_project_path(studio, project)
        capture.call("project-home")
        find(".project-options summary").click unless has_selector?(".project-options[open]", wait: 0)
    click_button "Customize layout"
        assert_selector "#project-customize:popover-open"
        assert_no_selector ".project-options[open]"
        capture.call("project-customize")
        within("#project-customize") { click_button "Close" }
        find(".project-options summary").click unless has_selector?(".project-options[open]", wait: 0)
    click_button "Arrange cards"
        assert_no_selector ".project-options[open]"
        assert_selector ".layout-arranging .arranging-banner"
        capture.call("project-arrange")
        visit studio_project_conversations_path(studio, project)
        capture.call("conversations")
        visit studio_project_artifacts_path(studio, project)
        capture.call("files")
        visit work_studio_project_path(studio, project)
        capture.call("project-tasks")
        find("a[aria-label='Details for #{task.title}']").click
        assert_selector "dialog[open] #task-details-form"
        capture.call("project-task-panel")
        click_button "Close task details"
      end
    end
    File.write(output.join("viewport-proof.json"), JSON.pretty_generate(proof))
  end

  test "inline studio composer submits to the chosen project" do
    studio = Studio.create!(name: "Composer studio")
    studio.memberships.create!(user: users(:one))
    studio.projects.create!(title: "First project")
    chosen = studio.projects.create!(title: "Chosen project")
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    visit studio_tasks_path(studio)
    fill_in "Add task", with: "#Chosen"
    click_button "#Chosen project"
    fill_in "Add task", with: "Book the room"
    assert page.evaluate_script("document.querySelector('.editor-add-task').checkValidity()")
    find_field("Add task").send_keys(:enter)
    assert_selector ".studio-task-list", text: "Book the room"
    assert_equal chosen.id, Task.find_by!(title: "Book the room").project_id
  end
end
