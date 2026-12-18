require "application_system_test_case"

# @covers PROJECT_WORK.structure
class StudioTasksTest < ApplicationSystemTestCase
  setup do
    @studio = Studio.create!(name: "Daily workspace")
    @studio.memberships.create!(user: users(:one))
    @project = @studio.projects.create!(title: "Album")
    @task = @project.tasks.create!(title: "Mix vocals")
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
  end

  test "home opens a task panel and workspace deletes with undo on phone and desktop" do
    visit studio_path(@studio)
    within(".studio-tasks:not(.delegated-tasks) .studio-task-list") { click_link "Mix vocals" }
    assert_selector "dialog[open] #task-details-form"
    click_button "Close task details"
    visit studio_tasks_path(@studio)
    [ [ 1440, 1000 ], [ 390, 844 ] ].each do |width, height|
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: height, deviceScaleFactor: 1, mobile: false)
      %w[light dark].each do |theme|
        page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: theme } ])
        assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth"), "Overflow at #{width}px in #{theme}"
      end
    end
    find("a[data-turbo-frame=task_details]", text: "Mix vocals", exact_text: true).click
    click_button "Delete task"
    assert_no_selector ".studio-task-list [data-task-id='#{@task.id}']"
    click_button "Undo"
    assert_selector ".studio-task-list [data-task-id='#{@task.id}']"
  end

  test "daily task properties save inline and keyboard shortcut focuses search" do
    visit studio_tasks_path(@studio)
    within("[data-task-id='#{@task.id}']") { select "In progress", from: "Task status" }
    assert_selector "[data-task-id='#{@task.id}'][data-state=in_progress]"
    assert_equal "in_progress", @task.reload.status
    person = @studio.people.find_by!(user: users(:one))
    within("[data-task-id='#{@task.id}']") { select person.studio_name, from: "Assigned to" }
    assert_selector "[data-task-id='#{@task.id}'] .task-assignee", text: person.studio_name.split.map(&:first).first(2).join.upcase
    assert_equal person.id, @task.reload.assignee_id
    find("body").send_keys([ :control, "k" ])
    assert_equal "Search", page.evaluate_script("document.activeElement.placeholder")
    find_field("Search this studio").send_keys(:escape)
  end

  test "queued rapid entry preserves the next draft and editor supports completion and undo" do
    visit work_studio_project_path(@studio, @project)
    page.execute_script("const original = window.fetch; window.fetch = async (...args) => { await new Promise(resolve => setTimeout(resolve, 350)); return original(...args) }")
    fill_in "new-task-title", with: "First rapid task"
    find("#new-task-title").send_keys(:enter)
    fill_in "new-task-title", with: "Second rapid task"
    find("#new-task-title").send_keys(:enter)
    fill_in "new-task-title", with: "Unsent draft"
    assert_selector ".editor-task input[value='First rapid task']"
    assert_selector ".editor-task input[value='Second rapid task']"
    assert_field "new-task-title", with: "Unsent draft"
    find("button[aria-label='Complete Mix vocals']").click
    assert_selector "[data-task-id='#{@task.id}'][data-state=done]"
    fill_in "task-#{@task.id}-title", with: ""
    find("#task-#{@task.id}-title").send_keys(:backspace)
    assert_no_selector ".editor-task[data-task-id='#{@task.id}']"
    click_button "Undo"
    assert_selector ".editor-task[data-task-id='#{@task.id}']"
    assert_field "new-task-title", with: "Unsent draft"
  end
  test "failed creation keeps the next draft and offers a retry of the unsaved task" do
    visit work_studio_project_path(@studio, @project)
    page.execute_script(<<~JS)
      const original = window.fetch
      let fail = true
      window.fetch = async (...args) => {
        if (fail) {
          fail = false
          await new Promise(resolve => setTimeout(resolve, 350))
          return new Response(JSON.stringify({ error: "Could not save" }), { status: 422 })
        }
        return original(...args)
      }
    JS
    fill_in "new-task-title", with: "Keep this failed task"
    find("#new-task-title").send_keys(:enter)
    fill_in "new-task-title", with: "Next draft"
    click_button "Retry saving Keep this failed task"
    assert_selector ".editor-task input[value='Keep this failed task']"
    assert_field "new-task-title", with: "Next draft"
  end
  test "grammar keyboard picks recent project and date then inline editing and favorites work" do
    other = @studio.projects.create!(title: "Sleeve")
    visit studio_project_path(@studio, @project)
    visit studio_path(@studio)
    within(".projects-panel") do
      assert_equal "Album", first(".project-summary strong").text
      fill_in "Search projects", with: "Sleeve"
      assert_no_link "Album"
      assert_link "Sleeve"
      find('button[aria-label="Favorite Sleeve"]').click
    end
    assert_selector ".toast-region .flash", text: "Project favorited."
    within(".projects-panel") do
      click_link "Favorites"
      assert_link "Sleeve"
      assert_no_link "Album"
    end
    ProjectPreference.where(user: users(:one), project: @project).update_all(last_accessed_at: 31.seconds.ago)
    visit studio_project_path(@studio, @project)
    visit studio_path(@studio)
    fill_in "Add task", with: "Book room !tomorrow"
    find("#studio-new-task-title").send_keys(:enter)
    assert_selector ".grammar-pills", text: (@studio.today + 1).strftime("%-d %b")
    find("#studio-new-task-title").send_keys(:enter)
    assert_selector ".grammar-hint", text: "Choose a #project (press Enter for Album)"
    find("#studio-new-task-title").send_keys(:enter)
    assert_selector ".studio-task-list", text: "Book room"
    created = @project.tasks.find_by!(title: "Book room")
    assert_equal @studio.today + 1, created.target_on
    within("[data-task-id='#{created.id}']") do
      find('button[aria-label="Edit Book room"]').click
      fill_in "Task title", with: "Book bigger room"
      find_field("Task title").send_keys(:escape)
      assert_link "Book room"
      find('button[aria-label="Edit Book room"]').click
      fill_in "Task title", with: "Book bigger room"
      find_field("Task title").send_keys(:enter)
    end
    assert_link "Book bigger room"
    assert_equal "Book bigger room", created.reload.title
    other.tasks.create!(title: "Completed sleeve", status: "done")
    within(".studio-tasks:not(.delegated-tasks)") { click_link "All tasks", exact_text: false }
    assert_link "Completed sleeve"
  end
  test "selected person stays resolved after choosing a project and Enter delegates" do
    @studio.memberships.create!(user: users(:two), display_name: "Mira Rao")
    person = @studio.people.find_by!(user: users(:two))
    project = @studio.projects.create!(title: "Sleeve & print")
    visit studio_path(@studio)
    fill_in "Add task", with: "This is a test @Mira"
    within(".mention-picker") { find("button[data-person-id='#{person.id}']").click }
    assert_selector ".mention-inline-pill", text: "@Mira Rao", visible: false
    metrics = page.evaluate_script("['#studio-new-task-title', '.editor-add-task .mention-backdrop'].map(selector => { const style = getComputedStyle(document.querySelector(selector)); return ['fontFamily', 'fontSize', 'fontWeight', 'lineHeight', 'letterSpacing'].map(key => style[key]) })")
    assert_equal metrics.first, metrics.last
    assert_no_text "from title mention"
    assert_no_selector ".mention-picker:not([hidden])"
    find_field("Add task").send_keys("#Sleeve")
    within(".grammar-picker") { click_button "#Sleeve & print" }
    assert_selector ".grammar-pill", text: "#Sleeve & print"
    assert_no_selector ".mention-picker:not([hidden])"
    assert_no_text "No matching people"
    submit = find(".editor-add-task button[type=submit]", visible: false)
    assert_operator page.evaluate_script("arguments[0].getBoundingClientRect().width", submit), :<=, 1
    find_field("Add task").send_keys(:enter)
    click_link "Tasks I've assigned"
    assert_selector ".studio-tasks .studio-task-list", text: "This is a test @Mira Rao"
    task = project.tasks.find_by!(title: "This is a test @Mira Rao")
    assert_equal person.id, task.assignee_id
  end

  test "project person and date grammar delegates with valid mention references" do
    @studio.memberships.create!(user: users(:two))
    person = @studio.people.find_by!(user: users(:two))
    visit studio_path(@studio)
    within(".editor-add-task") do
      fill_in "Add task", with: "#Album"
      click_button "#Album"
      fill_in "Add task", with: "Mix @"
      within(".mention-picker") { find("button[data-person-id='#{person.id}']").click }
      find("#studio-new-task-title").send_keys(" !today")
      find("#studio-new-task-title").send_keys(:enter)
      find_field("Add task").send_keys(:enter)
    end
    click_link "Tasks I've assigned"
    assert_selector ".studio-tasks", text: "Mix @#{person.studio_name}"
    created = @project.tasks.order(:id).last
    assert_equal person.id, created.assignee_id
    assert_equal @studio.today, created.target_on
    assert_equal 1, created.mention_occurrences.count
  end
end
