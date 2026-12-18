require "application_system_test_case"

# @covers PROJECT_WORK.structure
class TaskCommentsPopoverBrowserTest < ApplicationSystemTestCase
  test "unread comments open beside the trigger and replies stay in place across surfaces" do
    studio = Studio.create!(name: "Comment Studio")
    studio.memberships.create!(user: users(:one), default_studio: true)
    studio.memberships.create!(user: users(:two), display_name: "Mira Rao")
    project = studio.projects.create!(title: "Autumn sessions")
    person = studio.people.find_by!(user: users(:two))
    task = project.tasks.create!(title: "Agree the first mix", assignee: person, target_on: Date.current + 2.days, plan_actor: users(:one))
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector "h1", text: studio.name
    output = Rails.root.join("tmp/screenshots/ui-rebuild")
    FileUtils.mkdir_p(output) unless ENV["CI"]
    matrix = ENV["CI"] ? [ [ 1440, "light" ], [ 390, "dark" ] ] : [ [ 1440, "light" ], [ 1440, "dark" ], [ 390, "light" ], [ 390, "dark" ] ]
    matrix.each do |width, theme|
      TaskRead.where(task: task).delete_all
      task.comments.delete_all
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: width == 390 ? 844 : 900, deviceScaleFactor: 1, mobile: width == 390)
      page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: width == 390)
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: theme } ])
      visit studio_path(studio, tasks_view: "open")
      trigger = find("[data-comments-task-id='#{task.id}']")
      trigger.click
      assert_selector ".task-comments-popover:popover-open .popover-comment-composer"
      assert_no_selector ".task-comments-popover .popover-comment-list"
      assert_no_text "No comments yet"
      wait_for_popover_animations
      assert_anchored(trigger)
      assert_touch_targets
      save_screenshot output.join("task-comments-popover-empty-#{width}-#{theme}.png") unless ENV["CI"]
      page.send_keys(:escape)
      assert_no_selector ".task-comments-popover:popover-open"

      2.times { |i| task.comments.create!(project: project, user: users(:two), body: "Mix review #{i + 1}: keep the warmer direction.") }
      visit studio_path(studio, tasks_view: "open")
      trigger = find("[data-comments-task-id='#{task.id}']")
      assert_equal "2", trigger["data-unread-count"]
      save_screenshot output.join("task-comments-unread-row-#{width}-#{theme}.png") if width == 1440 && !ENV["CI"]
      trigger.click
      assert_selector ".task-comments-popover:popover-open .popover-comment", count: 2
      assert_no_selector "dialog[open]"
      assert_selector ".task-comments-trigger.has-comments[data-unread-count='0']"
      wait_for_popover_animations
      assert_anchored(trigger)
      assert_touch_targets
      save_screenshot output.join("task-comments-popover-open-#{width}-#{theme}.png") unless ENV["CI"]
      within ".task-comments-popover" do
        fill_in "Your comment", with: "Thanks "
        find("button[aria-label='Mention someone']").click
        find("[data-person-id='#{person.id}']").click
        find_field("Your comment").send_keys(" — let's use this mix", :enter)
        assert_selector ".comment-body", text: "let's use this mix"
        assert_selector ".comment-body .chat-mention"
        assert_field "Your comment", with: ""
      end
      wait_for_popover_animations
      save_screenshot output.join("task-comments-popover-replied-#{width}-#{theme}.png") if width == 1440 && !ENV["CI"]
      assert_current_path studio_path(studio, tasks_view: "open")
      assert_selector ".task-comments-trigger[data-total-count='3'][data-unread-count='0']"
      assert_equal person.id, task.comments.order(:id).last.mention_references.first["person_id"]
      page.send_keys(:escape)
      assert_no_selector ".task-comments-popover:popover-open"
      visit work_studio_project_path(studio, project)
      save_screenshot output.join("low-eye-travel-project-tasks-1440-light.png") if width == 1440 && theme == "light" && !ENV["CI"]
      trigger = find("[data-comments-task-id='#{task.id}']")
      trigger.click
      assert_selector ".task-comments-popover:popover-open .popover-comment", count: 3
      assert_no_selector "dialog[open]"
      assert_anchored(trigger)
      trigger.click
      assert_no_selector ".task-comments-popover:popover-open"
      visit studio_project_path(studio, project)
      find(".home-task-copy .task-comments-trigger").click
      assert_selector ".task-comments-popover:popover-open .popover-comment", count: 3
    end
  end

  private
    def wait_for_popover_animations
      page.driver.browser.execute_async_script("Promise.all(document.querySelector('.task-comments-popover').getAnimations({subtree: true}).map(a => a.finished.catch(() => {}))).then(arguments[0])")
    end

    def assert_touch_targets
      [ "button[aria-label='Mention someone']", "button[aria-label='Post comment']" ].each do |selector|
        button = find(".task-comments-popover #{selector}")
        assert page.evaluate_script("(() => { const r = arguments[0].getBoundingClientRect(); return r.width >= 44 && r.height >= 44; })()", button)
      end
    end
    def assert_anchored(trigger)
      assert page.evaluate_script(<<~JS, trigger)
        (() => {
        const b = arguments[0].getBoundingClientRect(), p = document.querySelector('.task-comments-popover').getBoundingClientRect();
        return (Math.abs(p.top - b.bottom) < 20 || Math.abs(b.top - p.bottom) < 20) && p.left >= 0 && p.right <= innerWidth && document.documentElement.scrollWidth <= innerWidth;
      })()
      JS
    end
end
