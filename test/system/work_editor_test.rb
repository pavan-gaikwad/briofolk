require "application_system_test_case"

class WorkEditorBrowserTest < ApplicationSystemTestCase
  test "grouped tasks support all states inline phases assignment and reordering" do
    studio = Studio.create!(name: "Small Hours")
    studio.memberships.create!(user: users(:one))
    project = studio.projects.create!(title: "A short film")
    phase = project.phases.create!(title: "Production")
    first = project.tasks.create!(title: "Storyboard", phase: phase)
    second = project.tasks.create!(title: "Shoot", position: 1)
    first.subtasks.create!(title: "Pencils")
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "light" } ])
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector "button[aria-label='Account menu']"
    visit work_studio_project_path(studio, project)
    assert_selector ".task-list-group[open]", count: 2
    assert_selector ".editor-task", count: 2
    fill_in "Add task", with: "Edit film"
    find_field("Add task").send_keys(:enter)
    assert_selector ".editor-task", count: 3
    assert_field "Add task", with: ""
    within "[data-task-id='#{first.id}']" do
      fill_in "Task name", with: "Draw storyboard"
      find_field("Task name").send_keys(:enter)
    end
    assert_selector "[data-task-id='#{first.id}'][data-version='1']"
    { "In progress" => "in_progress", "Done" => "done", "Not doing" => "not_doing", "Open" => "todo" }.each do |label, state|
      within "[data-task-id='#{first.id}']" do
        select label, from: "Task status"
      end
      assert_selector "[data-task-id='#{first.id}'][data-state='#{state}']"
      assert_equal state, first.reload.status
    end
    within "[data-task-id='#{second.id}']" do
      select "Production", from: "Phase"
    end
    assert_selector "[data-task-id='#{second.id}'][data-phase-id='#{phase.id}']"
    within "[data-task-id='#{second.id}']" do
      select users(:one).name, from: "Assigned to"
    end
    assert_selector "[data-task-id='#{second.id}'][data-version='2']"
    assert_equal studio.people.find_by!(user: users(:one)), second.reload.assignee
    page.execute_script("const input = document.getElementById(arguments[0]); input.value = '2026-10-01'; input.dispatchEvent(new Event('change', {bubbles: true}))", "task-#{second.id}-date")
    assert_selector "[data-task-id='#{second.id}'][data-version='3']"
    assert_equal Date.new(2026, 10, 1), second.reload.target_on
    milestone = project.milestones.create!(title: "Production approved", target_on: Date.new(2026, 10, 1), phase: phase, plan_actor: users(:one))
    page.execute_script("const input = document.getElementById(arguments[0]); input.value = '2026-10-01'; input.dispatchEvent(new Event('change', {bubbles: true}))", "task-#{first.id}-date")
    assert_selector "#milestone-row-#{milestone.id}", text: "Production approved"
    assert_selector "[data-task-id='#{first.id}'][data-date='2026-10-01']"
    find("[data-task-id='#{second.id}']").hover
    find("[data-task-id='#{second.id}'] .task-grip").send_keys(:arrow_up)
    assert_selector ".editor-task:first-child[data-task-id='#{second.id}']"
    assert_equal phase, second.reload.phase
    # Drag back below the first task, keeping the phase tag.
    page.execute_script("document.querySelector('[data-task-id=\"#{second.id}\"] .task-grip').dispatchEvent(new PointerEvent('pointerdown', {bubbles: true, button: 0}))")
    assert_selector ".editor-task.is-dragging"
    page.execute_script("const rect = document.querySelector('[data-task-id=\"#{first.id}\"]').getBoundingClientRect(); window.dispatchEvent(new PointerEvent('pointermove', {clientX: rect.x + 80, clientY: rect.bottom - 2})); window.dispatchEvent(new PointerEvent('pointerup'))")
    assert_selector ".editor-task:first-child[data-task-id='#{first.id}']"
    assert_equal phase, second.reload.phase
    production = ".task-list-group[data-phase-id='#{phase.id}']"
    find("#{production} summary").click
    fill_in "New list name", with: "Finishing"
    click_button "+ Add list"
    assert_selector ".task-list-group:not([open])[data-phase-id='#{phase.id}']"
    fill_in "Add task to Finishing", with: "Color grade"
    find_field("Add task to Finishing").send_keys(:enter)
    finishing = project.phases.find_by!(title: "Finishing")
    group = ".task-list-group[data-phase-id='#{finishing.id}']"
    assert_selector "#{group} .editor-task"
    within group do
      find("button[aria-label='Complete Color grade']").click
      assert_text "1/1 done"
    end
    click_button "Incomplete", exact: true
    assert_no_selector "#{group} .editor-task"
    click_button "Completed", exact: true
    assert_selector "#{group} .editor-task"
    click_button "All", exact: true
    find("#{production} summary").click
    page.execute_script(<<~JS, first.id, group)
      document.querySelector('[data-task-id="' + arguments[0] + '"] .task-grip').dispatchEvent(new PointerEvent("pointerdown", { bubbles: true, button: 0 }))
      const header = document.querySelector(arguments[1] + " summary")
      header.scrollIntoView({block: "center"})
      const rect = header.getBoundingClientRect()
      window.dispatchEvent(new PointerEvent("pointermove", {clientX: rect.left + 16, clientY: rect.top + 10}))
      window.dispatchEvent(new PointerEvent("pointerup"))
    JS
    assert_selector "#{group} [data-task-id='#{first.id}']"
    assert_equal finishing, first.reload.phase
    page.refresh
    assert_field "Task name", with: "Draw storyboard"
    assert_selector ".editor-task", count: 4
    assert page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")
    save_screenshot Rails.root.join("tmp/screenshots/work-editor-desktop.png")
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    assert page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")
    save_screenshot Rails.root.join("tmp/screenshots/work-editor-mobile.png")
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "dark" } ])
    assert_selector ".task-subtask-badge", text: "0/1"
    assert page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")
    save_screenshot Rails.root.join("tmp/screenshots/work-editor-dark.png")
  ensure
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [])
  end

  test "due date opens the calendar from anywhere on the control" do
    studio = Studio.create!(name: "Small Hours")
    studio.memberships.create!(user: users(:one))
    project = studio.projects.create!(title: "A short film")
    dated = project.tasks.create!(title: "Shoot", target_on: Date.new(2026, 10, 1), plan_actor: users(:one))
    undated = project.tasks.create!(title: "Storyboard", position: 1, plan_actor: users(:one))
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    visit work_studio_project_path(studio, project)
    page.execute_script(<<~JS)
      window.__datePicks = 0
      HTMLInputElement.prototype.showPicker = function() { window.__datePicks += 1 }
    JS

    [ dated, undated ].each do |task|
      control = find("[data-task-id='#{task.id}'] .task-due")
      width = control.native.size.width
      [ -width / 2 + 4, 0, width / 2 - 4 ].each do |offset|
        page.driver.browser.action.move_to(control.native, offset, 0).click.perform
      end
    end

    assert_equal 6, page.evaluate_script("window.__datePicks")
  end
end
