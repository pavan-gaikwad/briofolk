require "application_system_test_case"

class TaskPanelTest < ApplicationSystemTestCase
  test "right drawer edits comments attaches and preserves drafts without leaving the list" do
    studio = Studio.create!(name: "Panel studio")
    studio.memberships.create!(user: users(:one))
    project = studio.projects.create!(title: "Short film")
    task = project.tasks.create!(title: "Review the first cut")
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector "button[aria-label='Account menu']"
    visit work_studio_project_path(studio, project)
    assert_selector ".editor-task > .task-check:first-child", visible: :all
    assert_no_selector ".task-menu"
    if page.evaluate_script("matchMedia('(hover: hover) and (pointer: fine)').matches")
      find("h2", text: "Tasks", exact_text: true).hover
      assert_equal "0", page.evaluate_script("getComputedStyle(document.querySelector('.task-grip')).opacity")
      find(".editor-task").hover
      assert_equal "1", page.evaluate_script("getComputedStyle(document.querySelector('.task-grip')).opacity")
    else
      assert_equal "0.55", page.evaluate_script("getComputedStyle(document.querySelector('.task-grip')).opacity")
    end
    find("a[aria-label='Details for #{task.title}']").click
    assert_selector "dialog[open] #task_description"
    assert_current_path work_studio_project_path(studio, project)
    assert_button "Save details", disabled: true
    within "nav[aria-label='Task sections']" do
      click_on "Comments"
    end
    assert page.evaluate_script("document.getElementById('task-comments-heading').getBoundingClientRect().top >= 100")
    assert page.evaluate_script("document.getElementById('task-comments-heading').getBoundingClientRect().top < innerHeight")
    within "dialog" do
      fill_in "Description", with: "Keep the opening quiet and leave room for the title."
      fill_in "Your comment", with: "A comment draft to keep."
      assert_text "Task saved."
      assert_button "Save details", disabled: true
      assert_field "Your comment", with: "A comment draft to keep."
      find_field("Your comment").send_keys([ :control, :enter ])
      assert_selector ".comment-body", text: "A comment draft to keep."
      assert_field "Your comment", with: ""
      assert_selector ".task-attach-fields"
      fill_in "HTTPS links", with: "http://example.com/rough-cut"
      click_on "Attach to task"
      assert_selector "[role='alert']", text: "HTTPS"
      assert_field "HTTPS links", with: "http://example.com/rough-cut"
      fill_in "HTTPS links", with: "https://example.com/rough-cut"
      attach_file "Files", Rails.root.join("test/fixtures/files/guest-note.txt"), visible: :all
      click_on "Attach to task"
      assert_selector ".file-rows li", count: 2
      assert_text "guest-note.txt"
      assert_text "https://example.com/rough-cut"
    end
    assert_equal "Keep the opening quiet and leave room for the title.", task.reload.description
    assert_equal 2, task.artifacts.count
    within "dialog nav[aria-label='Task sections']" do
      click_on "Overview"
    end
    page.execute_script("document.querySelector('dialog').scrollTop = 0")
    save_screenshot Rails.root.join("tmp/screenshots/task-panel-desktop.png")
    click_on "Close task details"
    assert_no_selector "dialog[open]"
    assert_selector ".row-comments[aria-label='Comments on #{task.title} (1)']"
    assert_equal "Details for #{task.title}", page.evaluate_script("document.activeElement.getAttribute('aria-label')")
    find("a[aria-label='Details for #{task.title}']").click
    within "dialog" do
      assert_field "Description", with: "Keep the opening quiet and leave room for the title."
      fill_in "Description", with: "Unsaved draft"
    end
    find_field("Description").send_keys(:tab, :tab)
    assert_text "Task saved."
    assert_equal "Unsaved draft", task.reload.description
    assert_selector "dialog[open]"
    within "dialog" do
      fill_in "Task name", with: "Review the opening sequence and first edit before sharing the final cut with the production team"
      find_field("Task name").send_keys(:enter)
      assert_text "Task saved."
      assert_button "Save details", disabled: true
      fill_in "Description", with: "Final description"
      click_on "Save details"
      assert_text "Task saved."
    end
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "dark" } ])
    page.execute_script("window.dispatchEvent(new Event('resize'))")
    assert page.evaluate_script("document.querySelector('dialog').scrollWidth <= innerWidth")
    page.execute_script("document.querySelector('dialog').scrollTop = 0")
    assert page.evaluate_script("document.querySelector('.panel-task-title').scrollHeight <= document.querySelector('.panel-task-title').clientHeight + 2")
    save_screenshot Rails.root.join("tmp/screenshots/task-panel-mobile.png")
    find("dialog").send_keys(:escape)
    assert_no_selector "dialog[open]"
  ensure
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [])
  end

  test "project home opens a task in the side panel and keeps the card current" do
    studio = Studio.create!(name: "Home panel studio")
    studio.memberships.create!(user: users(:one))
    project = studio.projects.create!(title: "Campaign")
    task = project.tasks.create!(title: "Finish the draft", plan_actor: users(:one))
    task.subtasks.create!(title: "Proofread", done: true)
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    visit studio_project_path(studio, project)
    find("a#tasks-task-#{task.id}").execute_script("this.click()")
    assert_selector "dialog[open] #task_description"
    assert_current_path studio_project_path(studio, project)
    within "dialog" do
      title = find_field("Task name")
      title.execute_script("this.focus(); this.value = arguments[0]; this.dispatchEvent(new Event('input', { bubbles: true }))", "Finish the revised draft")
      find_field("Status").execute_script("this.value = 'in_progress'; this.dispatchEvent(new Event('change', { bubbles: true }))")
      assert_text "Task saved."
    end
    assert_selector "#tasks", text: "Finish the revised draft"
    assert_selector "#tasks", text: "In progress"
    assert_equal "Finish the revised draft", task.reload.title
    assert_equal [], page.evaluate_script(<<~JS)
      [...document.querySelector("dialog turbo-frame").querySelectorAll("input:not([type=hidden]):not([type=submit]), textarea, select")].filter(input => {
        if (input.type === "file") return input.files.length > 0
        if (input.tagName === "SELECT") return input.value !== ([...input.options].find(option => option.defaultSelected) || input.options[0])?.value
        return input.value !== input.defaultValue
      }).map(input => [input.name, input.value, input.defaultValue])
    JS
    find("button[aria-label='Close task details']").execute_script("this.click()")
    assert_no_selector "dialog[open]"
    assert_current_path studio_project_path(studio, project)
  end
  # @covers PROJECT_WORK.structure
  test "checklist edits preserve sibling drafts and update the row in place" do
    studio = Studio.create!(name: "Checklist")
    studio.memberships.create!(user: users(:one))
    project = studio.projects.create!(title: "Film")
    list = project.phases.create!(title: "Editing")
    task = project.tasks.create!(title: "First cut")
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector "button[aria-label='Account menu']"
    visit work_studio_project_path(studio, project)
    find("a[aria-label='Details for First cut']").click
    within "dialog" do
      click_button "Checklist"
      %w[Audio Color].each do |title|
        fill_in "New checklist item", with: title
        click_button "+ Add checklist item"
        assert_field "Checklist title for #{title}", with: title
        assert_field "New checklist item", with: ""
      end
      fill_in "Checklist title for Audio", with: "Mix audio"
      find("button[aria-label='Complete Color']").click
      assert_button "Checklist 1/2"
      assert_field "Checklist title for Audio", with: "Mix audio"
      find("button[aria-label='Save title for Audio']").click
      assert_field "Checklist title for Mix audio", with: "Mix audio"
      find("button[aria-label='Move Color up']").click
      assert_selector ".task-checklist li:first-child input[value='Color']"
      find("button[aria-label='Move Color down']").click
      assert_selector ".task-checklist li:last-child input[value='Color']"
    end
    assert_selector "#task-row-#{task.id} .task-subtask-badge", text: "1/2"
    within "dialog" do
      find("button[aria-label='Reopen Color']").click
      assert_button "Checklist 0/2"
      find("button[aria-label='Delete Color']").click
      assert_button "Checklist 0/1"
      find("button[aria-label='Delete Mix audio']").click
      assert_button "Checklist 0/0"
    end
    assert_no_selector "#task-row-#{task.id} .task-subtask-badge"
    find("button[aria-label='Close task details']").click
    assert_no_selector "dialog[open]"
    assert_empty task.subtasks.reload
    find("a[aria-label='Details for First cut']").click
    within "dialog" do
      select "Editing", from: "Phase"
      assert_text "Task saved."
      select "Done", from: "Status"
    end
    assert_selector ".task-list-group[data-phase-id='#{list.id}'] .editor-task[data-state='done']"
    assert_selector ".task-list-group[data-phase-id='#{list.id}'] .list-count", text: "1/1 done"
    assert_selector ".task-list-group[data-phase-id=''] .list-count", text: "0 tasks"
  end
end
